//
//  AboutSheet.swift
//  SetCraft iOS
//

import SwiftUI

/// „Über SetCraft": Version, Datenschutz, Quellcode und die Lizenzhinweise der
/// mitgelieferten Bibliotheken – das Gegenstück zum About-Fenster der Mac-App.
/// Für eine Weitergabe über den App Store nötig: Richtlinie 5.1.1 verlangt den
/// Link zur Datenschutzerklärung in der App, GRDB (MIT) und TagLib (MPL 1.1)
/// verlangen Copyright- bzw. Quellenhinweise.
///
/// Lizenz- und Rechtstexte stehen bewusst als `verbatim` da: Sie sind englische
/// Originaltexte und gehören nicht in den String-Katalog.
struct AboutSheet: View {

    static let privacyPolicyURL = URL(string: "https://synapsetm.github.io/SetCraft/privacy.html")!
    static let sourceCodeURL = URL(string: "https://github.com/synapsetm/SetCraft")!

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Version", value: Self.version)
                }

                Section("Privacy") {
                    Text("SetCraft doesn’t collect any data. Analysis runs on your device, and your files stay where they are.")
                    Text("When you complete tags with Discogs, the track’s title, artist and catalogue number are sent to Discogs.")
                    Link("Privacy Policy", destination: Self.privacyPolicyURL)
                }

                Section("Source Code") {
                    Text("SetCraft is free software under the GPLv3 or later.")
                    Link(destination: Self.sourceCodeURL) {
                        Text(verbatim: "github.com/synapsetm/SetCraft")
                    }
                }

                Section("Licenses") {
                    ForEach(Acknowledgement.all) { item in
                        NavigationLink {
                            AcknowledgementView(item: item)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: item.name)
                                Text(verbatim: item.license)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Text(verbatim: Acknowledgement.discogsNotice)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(verbatim: "Discogs")
                }
            }
            .themeForm()
            .navigationTitle("About SetCraft")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// „1.3 (40)" – Marketing-Version und Build-Nummer.
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }
}

/// Eine mitgelieferte Bibliothek mit dem Text, den ihre Lizenz in der App verlangt.
struct Acknowledgement: Identifiable {
    let name: String
    let license: String
    let text: String
    var id: String { name }

    static let all: [Acknowledgement] = [taglib, utfcpp, grdb]

    static let taglib = Acknowledgement(
        name: "TagLib",
        license: "Mozilla Public License 1.1",
        text: """
        Copyright © Scott Wheeler and the TagLib contributors.

        TagLib is used unmodified under the Mozilla Public License, version 1.1 \
        (https://www.mozilla.org/MPL/1.1/). Its source code is available at \
        https://taglib.org and https://github.com/taglib/taglib.
        """
    )

    static let utfcpp = Acknowledgement(
        name: "utfcpp",
        license: "Boost Software License 1.0",
        text: """
        Copyright 2006 Nemanja Trifunovic.

        Distributed under the Boost Software License, Version 1.0 \
        (https://www.boost.org/LICENSE_1_0.txt).
        """
    )

    static let grdb = Acknowledgement(
        name: "GRDB.swift",
        license: "MIT License",
        text: """
        Copyright (C) 2015-2025 Gwendal Roué

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
        """
    )

    /// Hinweis, den Apps mit Discogs-Daten üblicherweise zeigen.
    static let discogsNotice = "SetCraft uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC."
}

private struct AcknowledgementView: View {
    let item: Acknowledgement

    var body: some View {
        ScrollView {
            Text(verbatim: item.text)
                .font(.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .background(Theme.Palette.background)
        .navigationTitle(Text(verbatim: item.name))
        .navigationBarTitleDisplayMode(.inline)
    }
}
