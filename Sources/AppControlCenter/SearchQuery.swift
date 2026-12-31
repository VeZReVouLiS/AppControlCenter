import Foundation

/// A search that also works when the keyboard is set to the other language: "ασ" (the A and S keys
/// on a Greek layout) finds what "as" finds, and "hmer" finds "Ημερολόγιο".
struct SearchQuery {
    /// How an app matches. Text matched as typed is listed before keyboard-layout matches.
    enum Match: Int { case asTyped, otherLayout }

    private let text: String
    /// The same keys read on the other layout. Empty when that changes nothing.
    private let alternates: [String]

    var isEmpty: Bool { text.isEmpty }

    init(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        text = Self.normalize(trimmed)
        // On a Greek layout "ς" is the W key and "σ" the S key, so keep them apart: case folding would
        // merge them, and lowercasing a whole word would turn a last "Σ" into "ς".
        let plain = trimmed.folding(options: .diacriticInsensitive, locale: nil).map { $0.lowercased() }.joined()
        alternates = [
            String(plain.map { Self.greekToLatin[$0] ?? $0 }),
            // ";" is the accent key on a Greek layout, so it adds no letter of its own.
            String(plain.filter { $0 != ";" }.map { Self.latinToGreek[$0] ?? $0 }),
        ].filter { !$0.isEmpty && $0 != plain }
    }

    func match(name: String, bundleID: String?) -> Match? {
        let name = Self.normalize(name)
        if isEmpty || name.localizedStandardContains(text) || (bundleID?.localizedStandardContains(text) ?? false) {
            return .asTyped
        }
        // Names only: nearly every bundle identifier would match a letter or two ("com.apple…").
        return alternates.contains { name.localizedStandardContains($0) } ? .otherLayout : nil
    }

    /// Final sigma counts as a plain sigma, so "εφαρμογεσ" finds "Εφαρμογές".
    private static func normalize(_ s: String) -> String { s.replacingOccurrences(of: "ς", with: "σ") }

    // Same physical keys on the US and Greek layouts. W types the final sigma; names have it as "σ".
    private static let greekToLatin = Dictionary(uniqueKeysWithValues: zip(
        "ςερτυθιοπασδφγηξκλζχψωβνμ;", "wertyuiopasdfghjklzxcvbnmq"))
    private static let latinToGreek = Dictionary(uniqueKeysWithValues: zip(
        "wertyuiopasdfghjklzxcvbnm", "σερτυθιοπασδφγηξκλζχψωβνμ"))
}
