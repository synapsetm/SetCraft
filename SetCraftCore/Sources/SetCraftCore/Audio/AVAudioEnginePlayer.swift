import AVFoundation
import Foundation
import Network
import OSLog
import Observation

/// Eigene Queues fürs Materialisieren von Dateien. Bewusst **nicht** der
/// Cooperative Pool von Swift Concurrency: das Öffnen einer FileProvider-
/// Datei blockiert den Thread, bis der Provider sie geliefert hat — über
/// Mobilfunk/VPN sekundenlang. Auf dem Cooperative Pool würde das dessen
/// eng begrenzte Threads belegen.
///
/// Beide **seriell**, und getrennt nach Dringlichkeit. Das deckelt die Zahl
/// gleichzeitiger Downloads auf zwei: einen für den Track, den der Nutzer
/// hören will, einen spekulativen voraus. Eine `.concurrent`-Queue hatte hier
/// den gegenteiligen Effekt — zwanzig schnelle Skips starteten zwanzig
/// parallele Voll-Downloads, die sich gegenseitig (und den gerade laufenden
/// Track) die Bandbreite wegnahmen.
private let audioLoadQueue = DispatchQueue(
    label: "ch.buehler.beat.SetCraft.audio-load",
    qos: .userInitiated
)
private let audioLookaheadQueue = DispatchQueue(
    label: "ch.buehler.beat.SetCraft.audio-lookahead",
    qos: .utility
)

/// Sagt, ob das Gerät ueberhaupt einen Netzpfad hat.
///
/// Der Unterschied, auf den es ankommt: eine **langsame** Quelle (NAS über
/// Mobilfunk) darf beliebig lange brauchen — genau dafür ist der Prefetch da.
/// Eine **unerreichbare** Quelle (Flugmodus) soll sofort aufgeben, statt den
/// Nutzer minutenlang auf einen Spinner schauen zu lassen, bis der
/// `NSFileCoordinator` von selbst aufgibt. Deshalb wird nicht die Dauer
/// gemessen, sondern der Netzzustand gefragt.
///
/// Ein NAS im lokalen WLAN ohne Internet zählt als erreichbar — `NWPathMonitor`
/// meldet den WLAN-Pfad als `satisfied`. Nur wenn es gar keinen Pfad gibt, ist
/// die Antwort „offline".
private final class NetworkReachability: @unchecked Sendable {
    static let shared = NetworkReachability()

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var status: NWPath.Status?

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            lock.withLock { self.status = path.status }
        }
        monitor.start(queue: DispatchQueue(label: "ch.buehler.beat.SetCraft.reachability"))
    }

    /// `true` nur bei einer belastbaren Aussage. Solange der Monitor noch keinen
    /// Pfad geliefert hat, lautet die Antwort `false` — im Zweifel wird nicht
    /// abgebrochen, sondern gewartet wie bisher.
    var isDefinitelyOffline: Bool {
        lock.withLock { status != nil && status != .satisfied }
    }
}

/// Ergebnis einer Materialisierung. `offline` ist bewusst ein eigener Fall und
/// kein Text: die UI-Schicht formuliert daraus eine lokalisierte Meldung, der
/// Core hat keinen String-Katalog.
public enum MaterializeOutcome: Sendable {
    case ok
    case offline
    case missing
    /// Die Datei liess sich nicht öffnen (`AVAudioFile` scheitert schon beim
    /// Open) — anders als `failed`, wo sie sich öffnen, aber nicht
    /// vollständig lesen liess.
    case unreadable(reason: String)
    case failed(reason: String)
}

/// Continuation, die sich nur einmal fortsetzen laesst. Gebraucht, weil zwei
/// Quellen um die Antwort rennen: die eigentliche IO und der Offline-Wecker.
private final class OneShotContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<MaterializeOutcome, Never>?

    init(_ continuation: CheckedContinuation<MaterializeOutcome, Never>) {
        self.continuation = continuation
    }

    func resume(_ outcome: MaterializeOutcome) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: outcome)
    }
}

/// Abbruch-Signal über die Isolationsgrenze hinweg. Ein laufender
/// `AVAudioFile(forReading:)` lässt sich nicht unterbrechen — was dieses Flag
/// rettet, ist die **Warteschlange**: wer abgehängt wurde, bevor er dran war,
/// zieht ohne einen einzigen Byte Transfer ab.
private final class PrefetchCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}

@MainActor
@Observable
public final class AVAudioEnginePlayer: AudioEngine {

    private nonisolated static let log = Logger(
        subsystem: "ch.buehler.beat.SetCraft", category: "AudioEngine"
    )

    // MARK: - Public observable state

    public private(set) var isPlaying: Bool = false
    public private(set) var position: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var loadedURL: URL?

    /// Wird gefeuert, wenn ein Track natürlich zu Ende gespielt hat
    /// (nicht bei pause/seek/load). Beide Plattformen hängen sich hier ein,
    /// um automatisch zum nächsten Track in der Liste zu springen: iOS im
    /// `PlayerStore`, macOS in `ContentView.onAppear`. Am Listenende bleibt
    /// die Wiedergabe stehen, statt von vorn zu beginnen.
    public var onPlaybackEnded: (() -> Void)?

    /// Wird gefeuert, wenn das System die Engine angehalten hat
    /// (`AVAudioEngineConfigurationChange`, etwa beim Wechsel der Ausgabe
    /// auf AirPlay oder Bluetooth) und der Player deshalb pausiert ist. Die
    /// App muss danach ihre Anzeige nachziehen. Auf iOS ist das der
    /// Lock-Screen: er zeigt sonst weiter die alte Rate an.
    public var onPlaybackStoppedBySystem: (() -> Void)?

    /// Die Position, die der Nutzer in diesem Moment **hört** — nicht die,
    /// die der PlayerNode schon in den Graphen geschoben hat.
    ///
    /// `playerTime(forNodeTime: lastRenderTime).sampleTime` liefert die
    /// Sample-Position `S` des letzten Render-Zyklus. Zwei Dinge liegen
    /// zwischen `S` und dem Lautsprecher, und beide zeigen in die **Zukunft**:
    ///
    /// 1. `lastRenderTime.hostTime` ist nicht der Moment des Renderns, sondern
    ///    die anvisierte Ausgabezeit des gerade gerenderten Buffers. Gemessen
    ///    auf macOS liegt sie konstant **14–22 ms in der Zukunft**. Die Differenz
    ///    muss darum **signiert** bleiben — ein Clamp auf 0 macht die Korrektur
    ///    zu totem Code, weil `now >= hostTime` während der Wiedergabe nie gilt.
    /// 2. `outputLatency` ist die Strecke von diesem Node bis zur Emission:
    ///    TimePitch-Verarbeitung (gemessen 93 ms), Mixer und Hardware-Buffer,
    ///    bei Bluetooth zusätzlich die Funkstrecke (AirPods 150–200 ms).
    ///
    /// Also: hörbar ist `S − (hostTime − now) − outputLatency`, in Audio-Sekunden
    /// über `rate` skaliert. Beide Terme werden **abgezogen**; sie zu addieren
    /// schob die Anzeige um deren doppelten Betrag nach vorn — genau das war
    /// der „Waveform läuft dem Ton voraus"-Befund.
    public var livePosition: TimeInterval {
        audiblePosition() ?? position
    }

    /// Gemeinsame Rechnung für `livePosition`, den 30-Hz-Timer und `pause()`.
    /// Gibt `nil` zurück, solange nichts läuft oder noch kein Render-Zyklus
    /// stattgefunden hat.
    private func audiblePosition() -> TimeInterval? {
        guard isPlaying,
              let lastRender = playerNode.lastRenderTime,
              let playerTimeAtRender = playerNode.playerTime(forNodeTime: lastRender)
        else { return nil }

        let renderedSamples = seekFrame + playerTimeAtRender.sampleTime
        let renderedSeconds = TimeInterval(renderedSamples) / sampleRate

        // Signierter Abstand zur anvisierten Ausgabezeit: positiv, wenn sie
        // noch aussteht (Normalfall), negativ, wenn sie verstrichen ist.
        let nowHostTime = mach_absolute_time()
        let untilPresentation: TimeInterval
        if lastRender.hostTime >= nowHostTime {
            untilPresentation = AVAudioTime.seconds(forHostTime: lastRender.hostTime - nowHostTime)
        } else {
            untilPresentation = -AVAudioTime.seconds(forHostTime: nowHostTime - lastRender.hostTime)
        }

        let projected = renderedSeconds - (untilPresentation + outputLatency) * rate
        if projected > duration + 0.5 {
            logImplausiblePosition(
                projected: projected, renderedSamples: renderedSamples,
                playerSampleTime: playerTimeAtRender.sampleTime,
                untilPresentation: untilPresentation, renderTime: lastRender
            )
        }
        return min(max(0, projected), duration)
    }

    /// Wann die letzte Zeile von `logImplausiblePosition` geschrieben wurde.
    private var lastImplausibleLog: TimeInterval = -.infinity

    /// Diagnose, nichts sonst: Bei NAS-Tracks blieb der Playhead auf iOS nach
    /// einem Wechsel zu einer anderen Audio-App bzw. langer Sperre am Trackende
    /// stehen, während der Ton weiterlief. Zwei Erklärungen sind im Rennen: Die
    /// Rechnung oben läuft über die Dauer hinaus und der Clamp nagelt sie ans
    /// Ende, oder die `TimelineView` zeichnet nicht mehr (`WaveformTicker`).
    /// Steht diese Zeile nach dem Reproduzieren im Log, ist es die Rechnung.
    /// Höchstens eine Zeile alle 2 s, denn `livePosition` wird mit 60 Hz gelesen.
    /// Bewusst `.error`: wird auf dem Gerät persistiert und ist noch im
    /// Sysdiagnose, wenn der Befund erst später auffällt.
    private func logImplausiblePosition(
        projected: TimeInterval, renderedSamples: AVAudioFramePosition,
        playerSampleTime: AVAudioFramePosition, untilPresentation: TimeInterval,
        renderTime: AVAudioTime
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastImplausibleLog >= 2 else { return }
        lastImplausibleLog = now
        Self.log.error("""
            Implausible position: projected=\(projected, format: .fixed(precision: 2))s \
            duration=\(self.duration, format: .fixed(precision: 2))s \
            seekFrame=\(self.seekFrame) playerSampleTime=\(playerSampleTime) \
            renderedSamples=\(renderedSamples) sampleRate=\(self.sampleRate) \
            untilPresentation=\(untilPresentation, format: .fixed(precision: 3))s \
            outputLatency=\(self.outputLatency, format: .fixed(precision: 3))s rate=\(self.rate) \
            renderSampleTimeValid=\(renderTime.isSampleTimeValid) renderHostTimeValid=\(renderTime.isHostTimeValid) \
            engineRunning=\(self.engine.isRunning) nodePlaying=\(self.playerNode.isPlaying) \
            file=\(self.loadedURL?.lastPathComponent ?? "-", privacy: .public)
            """)
    }

    /// Zeit vom PlayerNode-Output bis zur hörbaren Emission.
    ///
    /// `playerNode.outputPresentationLatency` ist die semantisch richtige Größe
    /// und deckt bei lokaler Ausgabe alles ab (93 ms TimePitch + 1 ms Hardware; das
    /// `outputNode`-Pendant allein kennt die TimePitch-Latenz nicht).
    ///
    /// Ob der Node die Route kennt, ist aber nicht verlässlich — über
    /// Bluetooth liegen 150–200 ms Funkstrecke, über AirPlay deutlich mehr.
    /// Auf iOS weist die `AVAudioSession` sie in `outputLatency` aus, auf macOS
    /// das CoreAudio-Ausgabegerät (siehe `deviceOutputLatency`). Darum das
    /// **Maximum** beider Schätzungen derselben Strecke: das greift die Quelle
    /// ab, die von der Route weiß, ohne sie doppelt zu zählen.
    private var outputLatency: TimeInterval {
        // Gecacht, weil `livePosition` in einer 60-Hz-TimelineView gelesen wird
        // und diese Werte sonst 60-mal pro Sekunde auf dem MainActor abgefragt
        // würden — Node-Properties und Session- bzw. HAL-Properties, letztere
        // mit Weg zum Audio-Server. Die Latenz ändert sich nur beim
        // Routenwechsel, eine halbe Sekunde Nachlauf ist am Playhead nicht zu sehen.
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = cachedOutputLatency, now - cached.measuredAt < 0.5 {
            return cached.value
        }
        let pitchLatency = timePitch.bypass ? 0 : timePitch.latency
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        let routeLatency = session.outputLatency + session.ioBufferDuration + pitchLatency
        #else
        let routeLatency = (deviceOutputLatency() ?? 0) + pitchLatency
        #endif
        let value = max(playerNode.outputPresentationLatency, routeLatency)
        cachedOutputLatency = (value: value, measuredAt: now)
        return value
    }

    #if os(macOS)
    /// Latenz des Ausgabegeräts, an dem die Engine hängt, in Sekunden —
    /// das macOS-Gegenstück zu `AVAudioSession.outputLatency`.
    ///
    /// Der PlayerNode kennt die AirPlay-Strecke nicht; das Gerät meldet sie
    /// dagegen über den HAL. Summe aus Geräte-Latenz, Safety-Offset,
    /// IO-Buffer und Stream-Latenz — die Zerlegung, mit der CoreAudio selbst
    /// die Zeit vom Schreiben bis zur Emission beschreibt.
    private func deviceOutputLatency() -> TimeInterval? {
        let deviceID = engine.outputNode.auAudioUnit.deviceID
        guard deviceID != kAudioObjectUnknown else { return nil }

        func uint32(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> UInt32 {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
            return status == noErr ? value : 0
        }

        var rateAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var sampleRate: Float64 = 0
        var rateSize = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(deviceID, &rateAddress, 0, nil, &rateSize, &sampleRate) == noErr,
              sampleRate > 0
        else { return nil }

        var frames = uint32(kAudioDevicePropertyLatency, of: deviceID)
            + uint32(kAudioDevicePropertySafetyOffset, of: deviceID)
            + uint32(kAudioDevicePropertyBufferFrameSize, of: deviceID)

        // Stream-Latenz des ersten Ausgabe-Streams.
        var streamsAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var streamsSize: UInt32 = 0
        if AudioObjectGetPropertyDataSize(deviceID, &streamsAddress, 0, nil, &streamsSize) == noErr,
           streamsSize >= UInt32(MemoryLayout<AudioStreamID>.size) {
            var streams = [AudioStreamID](
                repeating: 0,
                count: Int(streamsSize) / MemoryLayout<AudioStreamID>.size
            )
            if AudioObjectGetPropertyData(deviceID, &streamsAddress, 0, nil, &streamsSize, &streams) == noErr {
                frames += uint32(kAudioStreamPropertyLatency, of: streams[0])
            }
        }

        return TimeInterval(frames) / sampleRate
    }
    #endif

    // Stored properties, damit @Observable die Änderungen mitbekommt und
    // SwiftUI-Views (Chips, Slider, Anzeige) sich erneuern. didSet syncht
    // den geklemmten Wert auf die nicht-observable Knoten des Audio-Graphen.
    public var rate: Double = 1.0 {
        didSet {
            let clamped = max(0.5, min(2.0, rate))
            varispeed.rate = Float(clamped)
            if rate != clamped { rate = clamped }
        }
    }

    public var pitchCents: Double = 0 {
        didSet {
            let clamped = max(-2400, min(2400, pitchCents))
            if pitchCents != clamped { pitchCents = clamped }
            syncPitch()
        }
    }

    /// Schreibt den vom Master-Key gesetzten Offset auf den TimePitch-Knoten.
    ///
    /// Das Tempo läuft nicht über diesen Knoten, sondern über `varispeed`:
    /// SetCraft spielt ohne Key-Lock, die Tonart verschiebt sich wie beim
    /// Plattenspieler mit dem Tempo (siehe `SPEC.md` §5b) — und genau das
    /// liefert reines Resampling ohne Artefakte. Der Phase-Vocoder des
    /// TimePitch verschmiert dagegen die Transienten; ohne Offset wird er
    /// deshalb ganz umgangen.
    private func syncPitch() {
        timePitch.pitch = Float(pitchCents)
        timePitch.bypass = pitchCents == 0
    }

    // MARK: - Private audio graph

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let varispeed = AVAudioUnitVarispeed()
    private let timePitch = AVAudioUnitTimePitch()

    private var audioFile: AVAudioFile?
    private var seekFrame: AVAudioFramePosition = 0
    private var positionTimer: Timer?

    /// Zuletzt gemessene Ausgabe-Latenz samt Zeitstempel (`systemUptime`, weil
    /// monoton). Siehe `outputLatency`.
    private var cachedOutputLatency: (value: TimeInterval, measuredAt: TimeInterval)?

    /// Jeder Aufruf von `scheduleFromSeekFrame()` erhöht den Zähler. Die
    /// Completion-Closure speichert ihren Generation-Wert und vergleicht ihn
    /// in handlePlaybackFinished. So lehnen wir Callbacks ab, die zum
    /// abgebrochenen alten Schedule gehören (sonst springt der Playhead
    /// nach einem Seek während der Wiedergabe wieder an den Trackanfang
    /// zurück, weil der alte Buffer als "fertig abgespielt" gemeldet wird).
    private var scheduleGeneration: Int = 0

    public init() {
        engine.attach(playerNode)
        engine.attach(varispeed)
        engine.attach(timePitch)
        engine.connect(playerNode, to: varispeed, format: nil)
        engine.connect(varispeed, to: timePitch, format: nil)
        engine.connect(timePitch, to: engine.mainMixerNode, format: nil)
        // Maximum statt des Standards 8: mehr überlappende Fenster, weniger
        // verwaschene Master-Key-Shifts, für etwas mehr CPU.
        timePitch.overlap = 32
        timePitch.bypass = true

        // Ändert sich die Hardware-Konfiguration (Ausgabe gewechselt, AirPlay,
        // Bluetooth, Sample-Rate), hält das System die Engine an und meldet
        // das hier. Ohne Reaktion stand der Player danach auf „spielt" bei
        // stummer Engine.
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleConfigurationChange()
            }
        }
    }

    /// Hält den Observer für `AVAudioEngineConfigurationChange`. Der Player
    /// lebt so lange wie die App, deshalb wird er nie abgemeldet.
    private var configurationObserver: NSObjectProtocol?

    /// Das System hat die Engine angehalten. Wenn sie gerade spielen sollte,
    /// wird das als Pause an der zuletzt hörbaren Stelle behandelt. Ein
    /// automatisches Weiterspielen gibt es bewusst nicht: verschwindet ein
    /// Kopfhörer, käme der Ton sonst kurz aus dem Lautsprecher. Bei AirPlay
    /// schickt iOS ohnehin einen Play-Befehl hinterher.
    private func handleConfigurationChange() {
        guard isPlaying, !engine.isRunning else { return }
        Self.log.notice("""
            Engine vom System angehalten (Konfiguration geändert), \
            pausiere bei \(self.position, format: .fixed(precision: 2))s
            """)
        pause()
        onPlaybackStoppedBySystem?()
    }

    // MARK: - AudioEngine

    /// Holt die Datei auf das Gerät, ohne den MainActor zu blockieren.
    ///
    /// `AVAudioFile(forReading:)` kehrt bei einer Datei, die über den
    /// FileProvider kommt (iCloud Drive, aber genauso ein SMB/NAS-Share aus
    /// der Files-App), erst zurück, wenn der Provider sie vollständig lokal
    /// materialisiert hat. Im Heim-WLAN fällt das nicht auf; über Mobilfunk
    /// oder VPN sind das mehrere Sekunden — auf dem MainActor also ein
    /// eingefrorenes UI.
    ///
    /// Genau dieser blockierende Open passiert hier auf einer eigenen Queue
    /// und wird sofort wieder verworfen. Das anschliessende `load(url:)` auf
    /// dem MainActor trifft dann auf die lokale Kopie und kehrt sofort zurück.
    ///
    /// Bei einer lokalen Datei kostet der Aufruf nur den Open — kein
    /// Sonderfall nötig.
    public nonisolated static func prefetch(
        url: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        switch await materialize(url: url, on: audioLoadQueue, onProgress: onProgress) {
        case .ok:
            return
        case .offline:
            throw AudioEngineError.sourceOffline
        case .missing:
            throw AudioEngineError.fileMissing
        case .unreadable(let reason):
            throw AudioEngineError.fileUnreadable(reason: reason)
        case .failed(let reason):
            throw AudioEngineError.fileUnavailable(reason: reason)
        }
    }

    /// Wie `prefetch(url:)`, aber spekulativ: für den Track, der als nächstes
    /// **wahrscheinlich** gebraucht wird. Eigene Queue mit niedrigerer
    /// Priorität, damit die Vorausschau dem Track, den der Nutzer gerade
    /// angetippt hat, nie im Weg steht.
    public nonisolated static func prefetchAhead(url: URL) async {
        // Spekulativ: ein Fehlschlag bricht hier nichts ab. Er steht aber im
        // Log, denn er ist die einzige Stelle, an der sich ablesen lässt, ob
        // der FileProvider im Hintergrund überhaupt noch liefert — und davon
        // hängt ab, wie weit ein Set ohne Bildschirm durchläuft.
        let outcome = await materialize(url: url, on: audioLookaheadQueue, onProgress: nil)
        switch outcome {
        case .ok:
            break
        case .offline:
            log.error("Vorausschau: \(url.lastPathComponent, privacy: .public) — Gerät offline.")
        case .missing:
            log.error("Vorausschau: \(url.lastPathComponent, privacy: .public) — Datei existiert nicht mehr.")
        case .unreadable(let reason), .failed(let reason):
            log.error("""
                Vorausschau gescheitert für \(url.lastPathComponent, privacy: .public): \
                \(reason, privacy: .public)
                """)
        }
    }

    /// Holt die Datei auf das Gerät.
    ///
    /// Beide Fehlerquellen wurden früher verschluckt — der `NSFileCoordinator`
    /// bekam eine `error`-Adresse, die niemand auslas, und der Open stand unter
    /// `try?`. Im Flugmodus lief der Load darum weiter, `AVAudioFile` öffnete
    /// den bereits gecachten Dateikopf (die Library liest beim Scan Tags, damit
    /// liegt der Anfang lokal vor), die Länge kam aus dem Header — und die
    /// Wiedergabe lief sichtbar los, ohne einen Ton. Genau der gemeldete Befund:
    /// „kein Audio, keine Fehlermeldung".
    private nonisolated static func materialize(
        url: URL,
        on queue: DispatchQueue,
        onProgress: (@Sendable (Double) -> Void)?
    ) async -> MaterializeOutcome {
        // Wer schon vor dem Einreihen abgebrochen wurde, fasst gar nichts an.
        if Task.isCancelled { return .ok }

        // Liegt die Wiedergabe-Kopie bereits vor, ist der Provider hier
        // fertig — und zwar endgültig: eine Kopie entsteht nur aus einem
        // vollständigen, byteweise gegengeprüften Durchlauf, halbe Dateien
        // bleiben unter `staging-…` liegen. Ein `stat` genügt als Beleg.
        //
        // Das war der Befund „Folgetrack scheitert beim Auto-Advance, per
        // Next-Taste geht derselbe Track sofort": der Load ging IMMER zuerst
        // hier durch und öffnete die Quelle über den FileProvider. Ist das
        // Gerät gesperrt oder die App im Hintergrund, liefert der Provider
        // nicht — und der Load endete mit `com.apple.coreaudio.avfaudio`,
        // während die Minuten zuvor angelegte Kopie unberührt danebenlag.
        // Genau die Abhängigkeit, die der `PlaybackCache` beseitigen soll.
        //
        // `existingCopy` frischt nebenbei die LRU-Position auf: der Track,
        // der gleich gespielt wird, ist damit der letzte, den die Verdrängung
        // anfasst.
        if PlaybackCache.shared.existingDecodedCopy(of: url) != nil
            || PlaybackCache.shared.existingCopy(of: url) != nil {
            onProgress?(1)
            return .ok
        }

        let cancellation = PrefetchCancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<MaterializeOutcome, Never>) in
                let once = OneShotContinuation(continuation)

                // Ohne Netzpfad hat der koordinierte Read keine Aussicht auf
                // Erfolg — er merkt es nur erst nach Minuten. Die kurze Gnadenfrist
                // ist für den Fall, dass die Datei längst lokal liegt: dann kehrt
                // die IO innerhalb von Millisekunden zurück und gewinnt das Rennen.
                if NetworkReachability.shared.isDefinitelyOffline {
                    DispatchQueue.global().asyncAfter(deadline: .now() + offlineGracePeriod) {
                        once.resume(.offline)
                    }
                }

                queue.async {
                    // Die Queue ist seriell — hier steht man ggf. hinter einem
                    // Vorgänger. Erst jetzt prüfen, ob das Ergebnis überhaupt
                    // noch jemanden interessiert: bei schnellem Durchskippen
                    // fallen so alle Zwischenstationen ohne IO weg.
                    guard !cancellation.isCancelled else {
                        once.resume(.ok)
                        return
                    }

                    // iCloud-Platzhalter: den Download anstossen, bevor der
                    // koordinierte Read darauf wartet.
                    //
                    // Diese Abfrage stand bis 2026-09-19 im `PlayerStore` — und
                    // zwar VOR dem ersten `await`, also synchron auf dem
                    // MainActor. `resourceValues` geht bei einer
                    // FileProvider-URL zum Provider; im Flugmodus mit einer
                    // unerreichbaren NAS kommt sie nicht zurück und hielt das
                    // ganze UI an, inklusive Scrollen und laufender Spinner.
                    // Hier liegt sie auf derselben Queue wie die IO, auf die
                    // sie sich bezieht.
                    if let values = try? url.resourceValues(forKeys: [
                        .isUbiquitousItemKey,
                        .ubiquitousItemDownloadingStatusKey
                    ]),
                       values.isUbiquitousItem == true,
                       values.ubiquitousItemDownloadingStatus != .current {
                        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                    }

                    // Die Begründung wird im Closure zu einem String gemacht,
                    // statt den NSError über die Isolationsgrenze zu schicken.
                    var failure: String?
                    var openFailed = false
                    var coordinatorError: NSError?
                    // Der `NSFileCoordinator` ist derselbe Weg, den
                    // `FolderScanner.collect` beim Verzeichnis-Lesen geht: er
                    // gibt dem Provider die Gelegenheit, die Datei
                    // bereitzustellen, statt uns einen Platzhalter
                    // unterzuschieben.
                    NSFileCoordinator().coordinate(
                        readingItemAt: url,
                        options: [],
                        error: &coordinatorError
                    ) { coordinatedURL in
                        // Öffnen genügt — dabei materialisiert der Provider.
                        // Das AVAudioFile verlässt diese Closure nie, überquert
                        // also keine Isolationsgrenze (es ist nicht Sendable);
                        // der eigentliche Load baut es ohnehin neu auf.
                        var needsTranscoding = false
                        do {
                            let file = try AVAudioFile(forReading: coordinatedURL)
                            // Ein Codec, den nur CoreMedia kann (Opus in M4A):
                            // AVAudioFile öffnet, liefert aber nichts. Dann
                            // wird dekodiert statt kopiert — für lokale
                            // Quellen genauso, es gibt keinen anderen Weg.
                            needsTranscoding = PlaybackTranscoder.needsTranscoding(file)
                            // Der Open ist billig (gemessen 0.0–0.6s): der
                            // Provider liefert nur den Kopf. Geprüft wird
                            // gleich durch die Kopie selbst — wer jedes Byte
                            // gelesen hat, braucht keine separate Probe.
                            if !needsTranscoding, !PlaybackCache.shared.shouldCache(url) {
                                failure = verifyReadable(file)
                            }
                        } catch {
                            failure = describe(error as NSError)
                            openFailed = true
                        }

                        if failure == nil, needsTranscoding {
                            log.notice("Dekodiere \(url.lastPathComponent, privacy: .public) für die Wiedergabe (Codec für AVAudioFile nicht lesbar).")
                            if case .sourceIncomplete(let reason) = PlaybackCache.shared.storeDecoded(
                                coordinatedURL,
                                cacheKey: url,
                                onProgress: onProgress
                            ) {
                                failure = reason
                            }
                            return
                        }

                        // Nur wenn die Datei als vollständig lesbar gilt: eine
                        // eigene Kopie anlegen, aus der später gespielt wird.
                        // Noch innerhalb der Koordination, weil der Provider hier
                        // garantiert Zugriff gewährt — und auf dieser Queue, weil
                        // Kopieren blockiert.
                        if failure == nil, PlaybackCache.shared.shouldCache(url) {
                            // Hier steckt der Download: die Kopie liest die
                            // Quelle häppchenweise und wartet dabei, bis der
                            // Provider die jeweilige Stelle geliefert hat. Der
                            // Fortschritt daraus ist der einzige, den es gibt.
                            //
                            // Nur ein Problem der QUELLE bricht den Load ab. Ist
                            // bloss der Cache nicht beschreibbar, wird von der
                            // Quelle gespielt — ein voller Cache darf die
                            // Wiedergabe nicht verhindern.
                            // Gelesen wird aus der koordinierten URL, abgelegt
                            // unter der ORIGINAL-URL: nur die kennt der spätere
                            // `existingCopy`-Aufruf im Load.
                            switch PlaybackCache.shared.store(
                                coordinatedURL,
                                cacheKey: url,
                                onProgress: onProgress
                            ) {
                            case .cached:
                                break
                            case .sourceIncomplete(let reason):
                                failure = reason
                            case .cacheUnavailable:
                                break
                            }
                        }

                    }
                    if let coordinatorError {
                        // Der Coordinator kommt zuerst: kann er die Datei nicht
                        // bereitstellen, lief die Closure oben gar nicht.
                        failure = describe(coordinatorError)
                    }
                    // Gescheitert UND keine Datei mehr am Pfad: verschoben
                    // oder gelöscht. Erst hier gefragt, nicht vorab — ein
                    // noch nicht geladenes iCloud-Item hat unter seinem
                    // echten Namen ebenfalls keine Datei, bis die
                    // Koordination sie heruntergeholt hat.
                    if failure != nil, !FileManager.default.fileExists(atPath: url.path) {
                        once.resume(.missing)
                        return
                    }
                    // Schon der Open scheiterte: kein Zugriff, beschädigt oder
                    // kein Audio. Eigener Fall, damit die UI einen Satz statt
                    // des nackten CoreAudio-Codes zeigen kann.
                    if let failure, openFailed {
                        once.resume(.unreadable(reason: failure))
                        return
                    }
                    once.resume(failure.map { .failed(reason: $0) } ?? .ok)
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    /// Wie lange bei bekannt fehlendem Netzpfad noch auf die IO gewartet wird,
    /// bevor `offline` gemeldet wird. Lang genug, dass ein rein lokaler Open
    /// gewinnt; kurz genug, dass niemand auf einen aussichtslosen Spinner starrt.
    private nonisolated static let offlineGracePeriod: TimeInterval = 3

    /// Macht aus einem `NSError` etwas, das in einer Meldung weiterhilft.
    /// `localizedDescription` allein liefert bei Datei-Fehlern die Cocoa-Floskel
    /// „The operation couldn’t be completed." — ohne Domain, Code und den
    /// eigentlich interessanten POSIX-Errno aus `NSUnderlyingError`. Gleiche
    /// Begründung wie bei den Tag-Write-Fehlern in `TagLibTrackStore`.
    private nonisolated static func describe(_ error: NSError) -> String {
        var parts = [error.localizedDescription]
        parts.append("(\(error.domain) \(error.code)")
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts[parts.count - 1] += ", \(underlying.domain) \(underlying.code)"
            if underlying.domain == NSPOSIXErrorDomain,
               let name = String(validatingCString: strerror(Int32(underlying.code))) {
                parts[parts.count - 1] += " — \(name)"
            }
        }
        parts[parts.count - 1] += ")"
        return parts.joined(separator: " ")
    }

    /// Lesbarkeitsprüfung für Quellen, die **nicht** in den Wiedergabe-Cache
    /// kopiert werden — also lokale Dateien, wo sie nichts kostet. Für
    /// Netz-Quellen übernimmt das die häppchenweise Kopie: wer jedes Byte
    /// gelesen hat, hat die Vollständigkeit bewiesen (`PlaybackCache`).
    ///
    /// Gelesen wird ein Puffer am **Ende** der Datei — ein stillschweigend
    /// kurzer oder leerer Read fällt sonst erst als Stille auf.
    private nonisolated static func verifyReadable(_ file: AVAudioFile) -> String? {
        let format = file.processingFormat
        let probeFrames: AVAudioFrameCount = 4_096
        guard file.length > 0 else {
            return "The file contains no audio data."
        }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: probeFrames) else {
            return nil   // Kein Urteil möglich — dann nicht im Weg stehen.
        }
        let tailStart = max(0, file.length - AVAudioFramePosition(probeFrames))
        do {
            file.framePosition = tailStart
            try file.read(into: buffer)
            guard buffer.frameLength > 0 else {
                return "The file could not be read completely — the source may be offline."
            }
        } catch {
            return error.localizedDescription
        }
        return nil
    }

    public func load(url: URL) throws {
        stopPlayback()

        // Aus der Cache-Kopie spielen, wenn es eine gibt: damit hängt die
        // Wiedergabe nicht mehr am FileProvider und übersteht einen Netzverlust,
        // ohne stumm weiterzulaufen. `loadedURL` bleibt bewusst die QUELLE — sie
        // ist die Identität des Tracks für Library, Tag-Writes und Waveform.
        // `existingCopy` kostet nur einen `stat`, ist auf dem MainActor also
        // unbedenklich; angelegt wird die Kopie im Prefetch.
        let file = try openForPlayback(url)
        audioFile = file
        loadedURL = url
        duration = TimeInterval(file.length) / file.processingFormat.sampleRate
        seekFrame = 0
        position = 0

        engine.disconnectNodeOutput(playerNode)
        engine.disconnectNodeOutput(varispeed)
        engine.disconnectNodeOutput(timePitch)

        // Die klassische `connect(_:to:format:)` meldet ein Format, mit dem sie
        // nichts anfangen kann, als Objective-C-Exception — und die kann Swift
        // nicht fangen, der Prozess stirbt. Bei einer Bibliothek aus fremden
        // Dateien ist das eine reale Absturzquelle. Ab iOS/macOS 27 gibt es
        // dieselbe Verbindung mit `error:`; dann landet ein unverdauliches
        // Format im `catch` des Aufrufers statt im Crash-Log.
        if #available(iOS 27.0, macOS 27.0, *) {
            try engine.connectNode(playerNode, to: varispeed, format: file.processingFormat)
            try engine.connectNode(varispeed, to: timePitch, format: file.processingFormat)
            try engine.connectNode(timePitch, to: engine.mainMixerNode, format: file.processingFormat)
        } else {
            engine.connect(playerNode, to: varispeed, format: file.processingFormat)
            engine.connect(varispeed, to: timePitch, format: file.processingFormat)
            engine.connect(timePitch, to: engine.mainMixerNode, format: file.processingFormat)
        }

        if !engine.isRunning {
            try startEngine()
        }
        // Neues Format, womöglich andere Node-Latenz — Messung nicht wiederverwenden.
        cachedOutputLatency = nil
        scheduleFromSeekFrame()
    }

    /// Öffnet die Datei, aus der gespielt wird — bevorzugt die lokale Kopie.
    ///
    /// Lässt sich die Kopie **nicht** öffnen, ist sie unbrauchbar (abgeschnitten,
    /// inzwischen verdrängt, nie fertig geschrieben). Sie fliegt weg, und der
    /// Aufrufer bekommt `cachedCopyUnusable` — sein Auftrag ist, die Datei noch
    /// einmal auf der Materialisierungs-Queue zu holen und es erneut zu
    /// versuchen. Bewusst **nicht** hier von der Quelle nachladen: das wäre
    /// blockierendes FileProvider-IO auf dem MainActor, genau das, was der
    /// Prefetch aus dem Weg räumen soll.
    ///
    /// Das war der Befund „Folgetrack spielt nicht, rote Meldung mit
    /// `com.apple.coreaudio.avfaudio`": ein einziger unbrauchbarer Puffer
    /// beendete die Wiedergabe, obwohl die Quelle in Ordnung war.
    private func openForPlayback(_ url: URL) throws -> AVAudioFile {
        if let decoded = PlaybackCache.shared.existingDecodedCopy(of: url) {
            do {
                let file = try AVAudioFile(forReading: decoded)
                guard file.length > 0 else { throw PlaybackTranscoder.Failure.noSamples }
                return file
            } catch {
                PlaybackCache.shared.invalidate(url)
                throw AudioEngineError.cachedCopyUnusable(reason: error.localizedDescription)
            }
        }
        guard let copy = PlaybackCache.shared.existingCopy(of: url) else {
            let file: AVAudioFile
            do {
                file = try AVAudioFile(forReading: url)
            } catch {
                throw AudioEngineError.fileUnavailable(reason: Self.describe(error as NSError))
            }
            // Nicht dekodierbar und (noch) keine dekodierte Kopie — etwa wenn
            // ein Aufrufer ohne `prefetch` lädt. Mit Meldung statt stumm.
            if PlaybackTranscoder.needsTranscoding(file) {
                throw AudioEngineError.fileUnavailable(
                    reason: PlaybackTranscoder.Failure.noSamples.localizedDescription
                )
            }
            return file
        }
        do {
            let file = try AVAudioFile(forReading: copy)
            // Rohe Kopie einer Datei mit Opus o. Ä. (angelegt vor dem
            // Dekodier-Pfad): unbrauchbar. Wegwerfen — der Wiederholversuch
            // des Aufrufers holt die Datei neu und dekodiert sie dabei.
            if PlaybackTranscoder.needsTranscoding(file) {
                PlaybackCache.shared.invalidate(url)
                throw AudioEngineError.cachedCopyUnusable(reason: "Codec needs decoding.")
            }
            return file
        } catch let error as AudioEngineError {
            throw error
        } catch {
            Self.log.error("""
                Wiedergabe-Kopie unbrauchbar für \(url.lastPathComponent, privacy: .public): \
                \(Self.describe(error as NSError), privacy: .public)
                """)
            PlaybackCache.shared.invalidate(url)
            throw AudioEngineError.cachedCopyUnusable(reason: Self.describe(error as NSError))
        }
    }

    public func unload() {
        stopPlayback()
        audioFile = nil
        loadedURL = nil
        duration = 0
        position = 0
        seekFrame = 0
    }

    public func play() {
        guard audioFile != nil else { return }
        if !engine.isRunning {
            do { try startEngine() } catch { return }
        }
        if !playerNode.isPlaying {
            playerNode.play()
        }
        isPlaying = true
        startPositionTimer()
    }

    public func pause() {
        guard isPlaying else { return }
        // Bewusst die HÖRBARE Position, nicht die gerenderte: `playerNode.stop()`
        // verwirft den gepufferten Vorlauf, der nie zu hören war. Vom gerenderten
        // Frame aus fortzusetzen überspränge genau diesen Vorlauf.
        //
        // Ist die Engine schon angehalten (Unterbrechung durch anderes Audio,
        // Wechsel der Ausgabe), gibt es keinen Render-Zeitpunkt mehr, und
        // `audiblePosition()` liefert nil. Dann gilt die zuletzt gemessene
        // `position`, die der 30-Hz-Timer bis zuletzt nachgeführt hat. Bis
        // 2026-12-16 blieb `seekFrame` in dem Fall auf dem Wert vom Laden
        // oder letzten Seek stehen: Der Track begann beim Weiterspielen von
        // vorn, während der Lock-Screen an der alten Stelle weiterzählte.
        let secs = audiblePosition() ?? position
        seekFrame = AVAudioFramePosition(secs * sampleRate)
        position = secs
        playerNode.stop()
        isPlaying = false
        stopPositionTimer()
        scheduleFromSeekFrame()
    }

    public func seek(to seconds: TimeInterval) {
        guard let file = audioFile else { return }
        let clamped = max(0, min(duration, seconds))
        seekFrame = AVAudioFramePosition(clamped * file.processingFormat.sampleRate)
        position = clamped

        let wasPlaying = isPlaying
        playerNode.stop()
        scheduleFromSeekFrame()
        if wasPlaying {
            if !engine.isRunning { try? startEngine() }
            playerNode.play()
        }
    }

    // MARK: - Internals

    private var sampleRate: Double {
        audioFile?.processingFormat.sampleRate ?? 44_100
    }

    private func startEngine() throws {
        do {
            try engine.start()
        } catch {
            throw AudioEngineError.engineStartFailed(underlying: error.localizedDescription)
        }
    }

    private func stopPlayback() {
        playerNode.stop()
        isPlaying = false
        stopPositionTimer()
    }

    private func scheduleFromSeekFrame() {
        guard let file = audioFile else { return }
        let startFrame = seekFrame
        let remaining = file.length - startFrame
        guard remaining > 0 else { return }
        scheduleGeneration &+= 1
        let myGeneration = scheduleGeneration
        playerNode.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(remaining),
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Stale-Callback verwerfen: gehört zu einem Schedule,
                // den ein späteres seek/pause/load längst abgebrochen hat.
                guard self.scheduleGeneration == myGeneration else { return }
                self.handlePlaybackFinished()
            }
        }
    }

    private func handlePlaybackFinished() {
        guard let file = audioFile else { return }
        // Only act if we played through to the end (not stopped by a seek/pause)
        if isPlaying {
            seekFrame = 0
            position = 0
            playerNode.stop()
            isPlaying = false
            stopPositionTimer()
            scheduleFromSeekFrame()
            _ = file
            onPlaybackEnded?()
        }
    }

    // MARK: - Position polling

    private func startPositionTimer() {
        stopPositionTimer()
        positionTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickPosition()
            }
        }
    }

    private func stopPositionTimer() {
        positionTimer?.invalidate()
        positionTimer = nil
    }

    /// Speist die @Observable-`position` mit derselben hörbaren Position wie
    /// `livePosition`. Damit sind Zeitanzeige, Mini-Player, Now-Playing und die
    /// iOS-Waveform latenz-korrigiert, ohne dass jeder Leser das wissen muss;
    /// `livePosition` bleibt der Weg für alles, was feiner als 30 Hz tickt.
    private func tickPosition() {
        guard isPlaying, let secs = audiblePosition() else { return }
        position = secs
    }
}
