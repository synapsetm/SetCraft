import AppKit

/// Was mit einer Datei geschehen soll, deren Name am Ziel schon vergeben ist.
enum FileConflictChoice: Sendable, Equatable {
    /// Bestehende Datei in den Papierkorb (ohne Papierkorb: löschen), neue an
    /// ihren Platz.
    case replace
    /// Neue Datei unter freiem Namen daneben («Track 2.mp3»).
    case keepBoth
    /// Diese und alle weiteren Dateien des Laufs nicht anfassen.
    case cancel
}

struct FileConflictDecision: Sendable {
    var choice: FileConflictChoice
    /// «Für alle übernehmen»: gilt für die restlichen Konflikte desselben Laufs.
    var applyToAll: Bool
}

/// Rückfrage bei einem Namenskonflikt beim Kopieren, Verschieben oder
/// Hineinziehen — nach Finder-Art. Die Logik dahinter steckt im
/// `LibraryViewModel` (`placement`), hier nur der Dialog.
enum FileConflictAlert {
    @MainActor
    static func ask(fileName: String, offerApplyToAll: Bool) -> FileConflictDecision {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "‘\(fileName)’ already exists at the destination.")
        alert.informativeText = String(
            localized: "Replace moves the existing file to the Trash. On volumes without a Trash, such as a NAS, it is deleted permanently."
        )
        // Erster Knopf ist der Default (Return): der Weg, der nichts zerstört.
        alert.addButton(withTitle: String(localized: "Keep Both"))
        let replace = alert.addButton(withTitle: String(localized: "Replace"))
        replace.hasDestructiveAction = true
        let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
        cancel.keyEquivalent = "\u{1b}"
        if offerApplyToAll {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = String(localized: "Apply to All")
        }

        let choice: FileConflictChoice
        switch alert.runModal() {
        case .alertFirstButtonReturn: choice = .keepBoth
        case .alertSecondButtonReturn: choice = .replace
        default: choice = .cancel
        }
        return FileConflictDecision(
            choice: choice,
            applyToAll: alert.suppressionButton?.state == .on
        )
    }
}
