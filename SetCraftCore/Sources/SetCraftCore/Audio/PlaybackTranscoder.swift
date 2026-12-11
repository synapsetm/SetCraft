import AVFoundation
import Foundation

/// Dekodiert eine Datei, die `AVAudioFile` nicht lesen kann, in eine
/// spielbare CAF (16-Bit-PCM).
///
/// **Warum.** `AVAudioPlayerNode` spielt nur aus einem `AVAudioFile`, und das
/// hängt am ExtAudioFile-Decoder. Der kennt nicht jeden Codec, den CoreMedia
/// kann: eine M4A mit **Opus** statt AAC (gefunden 2026-12-11, „Verbala –
/// Empire.m4a", YouTube-Download) öffnet er zwar, meldet aber `length == 0`,
/// und jeder `read` scheitert. Ergebnis: kein Ton, Playhead steht. Derselbe
/// Inhalt kommt über `AVAssetReader` sauber heraus — so wie im
/// Analyse-Fallback von `PCMLoader`.
///
/// Blockierendes IO, nur von einer eigenen Queue aus aufrufen.
enum PlaybackTranscoder {

    enum Failure: Error, LocalizedError {
        case noAudioTrack
        case readerFailed(String)
        case noSamples

        var errorDescription: String? {
            switch self {
            case .noAudioTrack: "The file contains no audio track."
            case .readerFailed(let reason): "The audio could not be decoded: \(reason)"
            case .noSamples: "The file contains no audio data."
            }
        }
    }

    /// Ob `AVAudioFile` die Datei zwar öffnet, aber nichts daraus liefern
    /// kann — das Kennzeichen eines Codecs, den nur CoreMedia beherrscht.
    static func needsTranscoding(_ file: AVAudioFile) -> Bool {
        file.length <= 0
    }

    /// Schreibt `source` dekodiert nach `destination` (CAF). `onProgress`
    /// bekommt den Anteil 0…1, geschätzt aus der Track-Dauer.
    static func decode(
        _ source: URL,
        to destination: URL,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws {
        let asset = AVURLAsset(url: source)
        let info = try PCMLoader.waitFor { () async throws -> TrackBox? in
            guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
            let timeRange = try await track.load(.timeRange)
            return TrackBox(track: track, durationSeconds: CMTimeGetSeconds(timeRange.duration))
        }
        guard let info else { throw Failure.noAudioTrack }

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw Failure.readerFailed(error.localizedDescription)
        }
        // Float32 interleaved in nativer Rate und Kanalzahl — die CAF
        // speichert 16 Bit, AVAudioFile wandelt beim Schreiben.
        let output = AVAssetReaderTrackOutput(track: info.track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw Failure.readerFailed("Unsupported audio track.")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw Failure.readerFailed(reader.error?.localizedDescription ?? "Reader did not start.")
        }

        var file: AVAudioFile?
        var buffer: AVAudioPCMBuffer?
        var written: Int64 = 0
        var expectedFrames: Double = 0

        while let sample = output.copyNextSampleBuffer() {
            let frames = CMSampleBufferGetNumSamples(sample)
            guard frames > 0,
                  let block = CMSampleBufferGetDataBuffer(sample),
                  let description = CMSampleBufferGetFormatDescription(sample),
                  let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)
            else { continue }

            if file == nil {
                let rate = asbd.pointee.mSampleRate
                let channels = AVAudioChannelCount(asbd.pointee.mChannelsPerFrame)
                guard rate > 0, channels > 0 else { throw Failure.noSamples }
                file = try AVAudioFile(
                    forWriting: destination,
                    settings: [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: rate,
                        AVNumberOfChannelsKey: channels,
                        AVLinearPCMBitDepthKey: 16,
                        AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false,
                        AVLinearPCMIsNonInterleaved: false
                    ],
                    commonFormat: .pcmFormatFloat32,
                    interleaved: true
                )
                if info.durationSeconds.isFinite, info.durationSeconds > 0 {
                    expectedFrames = info.durationSeconds * rate
                }
            }
            guard let file else { continue }

            if buffer == nil || buffer!.frameCapacity < AVAudioFrameCount(frames) {
                buffer = AVAudioPCMBuffer(
                    pcmFormat: file.processingFormat,
                    frameCapacity: AVAudioFrameCount(max(frames, 8_192))
                )
            }
            guard let buffer, let target = buffer.floatChannelData?[0] else {
                throw Failure.readerFailed("Could not allocate a decode buffer.")
            }
            let bytes = frames * Int(file.processingFormat.channelCount) * MemoryLayout<Float>.size
            // Kopieren statt Zeiger nehmen: ein CMBlockBuffer muss nicht
            // zusammenhängend sein.
            let status = CMBlockBufferCopyDataBytes(
                block, atOffset: 0, dataLength: bytes, destination: target
            )
            guard status == kCMBlockBufferNoErr else {
                throw Failure.readerFailed("Block copy failed (\(status)).")
            }
            buffer.frameLength = AVAudioFrameCount(frames)
            try file.write(from: buffer)
            written += Int64(frames)
            if expectedFrames > 0 {
                onProgress?(min(1, Double(written) / expectedFrames))
            }
        }

        if reader.status == .failed {
            throw Failure.readerFailed(reader.error?.localizedDescription ?? "Unknown error.")
        }
        guard written > 0 else { throw Failure.noSamples }
        onProgress?(1)
    }

    private struct TrackBox: @unchecked Sendable {
        let track: AVAssetTrack
        let durationSeconds: Double
    }
}
