//
//  LicenseTexts.swift
//  SetCraft (macOS + iOS)
//

import Foundation

/// Volltexte der Lizenzen, die mit den Apps ausgeliefert werden.
///
/// TagLib ist statisch gelinkt und steht (ohne die Tracker-Module, siehe
/// `Vendor/TagLib/build-taglib.sh`) ganz unter der MPL 1.1. Der Text liegt
/// unverändert aus `COPYING.MPL` der TagLib-Quelle als `MPL-1.1.txt` in
/// `Shared/` und landet so in allen drei App-Targets.
enum LicenseTexts {

    /// Mozilla Public License 1.1, oder ein Verweis auf die Online-Fassung,
    /// falls die Datei im Bundle fehlen sollte.
    static let mpl11: String = {
        if let url = Bundle.main.url(forResource: "MPL-1.1", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return "Mozilla Public License 1.1: https://www.mozilla.org/MPL/1.1/"
    }()
}
