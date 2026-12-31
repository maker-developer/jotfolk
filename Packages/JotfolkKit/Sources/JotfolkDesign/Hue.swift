import SwiftUI

// The colors of what people make: folders, tags, the options of a table, charts, months. All are
// as strong as one another (made in OKLCH, with one lightness and one chroma for each role), so
// none weighs more on the page than the next; by night they all come down a step together. The
// interface itself has only ink, three grays, one blue and one red (`Theme`).
//
// Eight a page can be born with, and four more to choose. Written by `.claude/local/hues.py`.

public enum Hue: String, CaseIterable, Sendable {
    case sky, sea, leaf, honey, coral, rose, plum, slate, mint, brick, cocoa, night

    /// A full coat: a folder, a tile, a bar in a chart. White reads on it.
    public var solid: Color {
        switch self {
        case .sky: .dynamic(light: 0x5E8DDB, dark: 0x547EC4)
        case .sea: .dynamic(light: 0x2B9EA3, dark: 0x268D92)
        case .leaf: .dynamic(light: 0x56A162, dark: 0x4D9057)
        case .honey: .dynamic(light: 0xCE9636, dark: 0xBA8831)
        case .coral: .dynamic(light: 0xDA7253, dark: 0xC4664A)
        case .rose: .dynamic(light: 0xD16B8C, dark: 0xBB607D)
        case .plum: .dynamic(light: 0x8C74CF, dark: 0x7C67B9)
        case .slate: .dynamic(light: 0x69778B, dark: 0x5C687A)
        case .mint: .dynamic(light: 0x44A386, dark: 0x3D9278)
        case .brick: .dynamic(light: 0xBA4F46, dark: 0xA5453C)
        case .cocoa: .dynamic(light: 0x8F6B57, dark: 0x7E5E4C)
        case .night: .dynamic(light: 0x373C50, dark: 0x2B2F41)
        }
    }

    /// The coat under it, for an edge or a fold.
    public var deep: Color {
        switch self {
        case .sky: .dynamic(light: 0x3963A9, dark: 0x335896)
        case .sea: .dynamic(light: 0x097175, dark: 0x036569)
        case .leaf: .dynamic(light: 0x2F763C, dark: 0x2B6836)
        case .honey: .dynamic(light: 0x9E6D06, dark: 0x8E6206)
        case .coral: .dynamic(light: 0xA84A2D, dark: 0x95432A)
        case .rose: .dynamic(light: 0x9F4463, dark: 0x8D3D58)
        case .plum: .dynamic(light: 0x634C9E, dark: 0x57438B)
        case .slate: .dynamic(light: 0x434F61, dark: 0x3A4454)
        case .mint: .dynamic(light: 0x14775E, dark: 0x166A54)
        case .brick: .dynamic(light: 0x882722, dark: 0x76221D)
        case .cocoa: .dynamic(light: 0x644533, dark: 0x573B2B)
        case .night: .dynamic(light: 0x16192A, dark: 0x0D111F)
        }
    }

    /// Its palest tint, behind words.
    public var wash: Color {
        switch self {
        case .sky: .dynamic(light: 0xE3EEFF, dark: 0x232F44)
        case .sea: .dynamic(light: 0xDCF2F3, dark: 0x183436)
        case .leaf: .dynamic(light: 0xE1F2E2, dark: 0x203523)
        case .honey: .dynamic(light: 0xF8EBD9, dark: 0x3B2C15)
        case .coral: .dynamic(light: 0xFFE7E0, dark: 0x412720)
        case .rose: .dynamic(light: 0xFEE6EB, dark: 0x41262E)
        case .plum: .dynamic(light: 0xEDEAFE, dark: 0x302B42)
        case .slate: .dynamic(light: 0xE9EDF2, dark: 0x2B2F35)
        case .mint: .dynamic(light: 0xDEF2EA, dark: 0x1C352C)
        case .brick: .dynamic(light: 0xFEE7E3, dark: 0x422723)
        case .cocoa: .dynamic(light: 0xF4EBE5, dark: 0x372C26)
        case .night: .dynamic(light: 0xEBEDF2, dark: 0x2D2F35)
        }
    }

    /// Words and signs in its color, on its wash or on the page.
    public var text: Color {
        switch self {
        case .sky: .dynamic(light: 0x2E518C, dark: 0xB7D2FF)
        case .sea: .dynamic(light: 0x045F62, dark: 0xA2DEE0)
        case .leaf: .dynamic(light: 0x21622E, dark: 0xB1DFB5)
        case .honey: .dynamic(light: 0x6E4B02, dark: 0xEDCB9A)
        case .coral: .dynamic(light: 0x823A24, dark: 0xFDC1AE)
        case .rose: .dynamic(light: 0x7F364F, dark: 0xFCBDCE)
        case .plum: .dynamic(light: 0x574586, dark: 0xD3C8FE)
        case .slate: .dynamic(light: 0x485364, dark: 0xC8D2E0)
        case .mint: .dynamic(light: 0x04614B, dark: 0xA8DFCB)
        case .brick: .dynamic(light: 0x833831, dark: 0xFFBFB6)
        case .cocoa: .dynamic(light: 0x684B3A, dark: 0xE4CBBD)
        case .night: .dynamic(light: 0x4D5264, dark: 0xCCD0E0)
        }
    }
}
