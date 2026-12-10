/// Editing operations on a facelet draft for the face editor. These edit a picture of the
/// cube (which colour is where); they are not cube moves, which stay in the core.
enum FaceEditing {
    /// Placeholder for a sticker with no colour yet.
    static let unset: Character = "?"

    /// A new editor draft: centres fixed (they define the faces, TDD §6), the rest unset.
    static var blank: String {
        String((0..<54).map { $0 % 9 == 4 ? Array(FaceLetter.solvedFacelets)[$0] : unset })
    }

    static func isCenter(_ index: Int) -> Bool { index % 9 == 4 }

    /// `facelets` with sticker `index` set to `letter`; centres never change.
    static func setting(_ facelets: String, at index: Int, to letter: Character) -> String {
        var chars = Array(facelets)
        guard chars.indices.contains(index), !isCenter(index) else { return facelets }
        chars[index] = letter
        return String(chars)
    }

    /// `facelets` with the nine stickers of `face` turned a quarter turn clockwise in the image.
    static func rotatingClockwise(_ facelets: String, face: FaceLetter) -> String {
        var chars = Array(facelets)
        let base = face.index * 9
        let old = Array(chars[base..<base + 9])
        for row in 0..<3 {
            for column in 0..<3 {
                chars[base + row * 3 + column] = old[(2 - column) * 3 + row]
            }
        }
        return String(chars)
    }

    /// `facelets` with every non-centre sticker of `face` unset.
    static func clearing(_ facelets: String, face: FaceLetter) -> String {
        var chars = Array(facelets)
        for i in 0..<9 where i != 4 { chars[face.index * 9 + i] = unset }
        return String(chars)
    }

    /// How many stickers show each colour.
    static func counts(_ facelets: String) -> [FaceLetter: Int] {
        var counts: [FaceLetter: Int] = [:]
        for c in facelets { if let f = FaceLetter(rawValue: c) { counts[f, default: 0] += 1 } }
        return counts
    }

    static func unsetCount(_ facelets: String) -> Int {
        facelets.filter { FaceLetter(rawValue: $0) == nil }.count
    }
}
