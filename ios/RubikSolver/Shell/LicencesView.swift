import SwiftUI

/// One third-party licence bundled from the repository's `licenses/` directory.
struct Licence: Identifiable, Equatable {
    let name: String
    let text: String
    var id: String { name }

    /// The text split at blank lines, with line breaks inside a paragraph joined.
    var paragraphs: [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }
            .filter { !$0.isEmpty }
    }

    /// Every `licenses/*.txt` in `bundle`, by name. `README.md` is the maintainers' index and
    /// is not shown.
    static func bundled(in bundle: Bundle = .main) -> [Licence] {
        guard let dir = bundle.url(forResource: "licenses", withExtension: nil),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "txt" }
            .compactMap { url in
                (try? String(contentsOf: url, encoding: .utf8)).map {
                    Licence(name: url.deletingPathExtension().lastPathComponent, text: $0)
                }
            }
            .sorted { $0.name < $1.name }
    }
}

/// Settings › Open-source licences (S1-26): the full text of every bundled licence.
struct LicencesView: View {
    private let licences = Licence.bundled()

    var body: some View {
        List {
            Section { Text(Strings.licencesIntro).foregroundStyle(Tokens.Colors.textSecondary) }
            ForEach(licences) { licence in
                Section {
                    // One text per paragraph, so long licences reflow at large text sizes.
                    ForEach(Array(licence.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        Text(verbatim: paragraph)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                } header: {
                    // An explicit text style: the list's default header style does not grow
                    // fully with Dynamic Type (accessibility audit).
                    Text(verbatim: licence.name)
                        .font(.headline)
                        .textCase(nil)
                }
                .accessibilityIdentifier("licence.\(licence.name)")
            }
        }
        .navigationTitle(Text(Strings.settingsLicences))
        .navigationBarTitleDisplayMode(.inline)
    }
}
