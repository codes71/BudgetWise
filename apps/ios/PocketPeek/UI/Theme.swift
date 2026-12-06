import CoreText
import SwiftUI
import UIKit

/// Pocket Peek design tokens. Every screen takes colours, spacing, radii and fonts from here.
///
/// Text: prefer `.ppText(.body)` on a view (it follows Dynamic Type and the app language).
/// Use `PP.Font.font(_:)` only where a bare `Font` value is required.
enum PP {
    // MARK: Colours (light appearance only; exact values from the Paper token board)

    enum Color {
        /// Screen background.
        static let paper = SwiftUI.Color(hex: 0xF4F3EC)
        /// Tracks, keypad, wells.
        static let paperDeep = SwiftUI.Color(hex: 0xE9E7DD)
        static let card = SwiftUI.Color(hex: 0xFFFFFF)
        /// Card border.
        static let line = SwiftUI.Color(hex: 0xE6E4DA)
        /// Separators inside cards.
        static let hairline = SwiftUI.Color(hex: 0xEEEDE5)
        static let ink = SwiftUI.Color(hex: 0x18201C)
        static let muted = SwiftUI.Color(hex: 0x5A635E)
        /// Primary buttons, links, selected.
        static let forest = SwiftUI.Color(hex: 0x143429)
        /// Selected chips, soft fills, positive. Never put Muted text on it.
        static let mint = SwiftUI.Color(hex: 0xCDEBDD)
        static let mintSoft = SwiftUI.Color(hex: 0xE9F4EE)
        /// Charts and progress fill.
        static let sage = SwiftUI.Color(hex: 0x6CB299)
        /// Rare highlight tag, one per screen at most.
        static let sun = SwiftUI.Color(hex: 0xF2B544)
        /// Over budget and destructive.
        static let clay = SwiftUI.Color(hex: 0xB4432A)
        static let claySoft = SwiftUI.Color(hex: 0xF6E3DC)
        /// Sheet grabber.
        static let grabber = SwiftUI.Color(hex: 0xC9C7BC)
    }

    // MARK: Spacing (4pt base)

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        /// Side padding for cards and buttons.
        static let screen: CGFloat = 16
        /// Side padding for titles and text sitting directly on the paper.
        static let screenText: CGFloat = 20
        /// Padding inside a card.
        static let card: CGFloat = 16
        /// Gap between two cards.
        static let cardGap: CGFloat = 12
    }

    // MARK: Radii

    enum Radius {
        static let image: CGFloat = 4
        /// Inputs, keypad keys, icon tiles.
        static let input: CGFloat = 10
        static let cardSmall: CGFloat = 16
        static let card: CGFloat = 20
        static let pill: CGFloat = 999
    }

    // MARK: Sizes

    enum Size {
        static let touch: CGFloat = 44
        static let button: CGFloat = 54
        static let chip: CGFloat = 36
        static let navBar: CGFloat = 52
        static let labeledRow: CGFloat = 52
        static let entryRow: CGFloat = 60
        static let iconTile: CGFloat = 36
        static let tabBar: CGFloat = 60
        /// Fixed label slot of a `LabeledRow`.
        static let labelSlot: CGFloat = 72
    }

    // MARK: Text styles

    enum TextStyle: CaseIterable {
        /// Fraunces 64/72, 500. The one big figure of a screen.
        case heroMoney
        /// Fraunces 24, 500. The "Ks" beside a hero figure.
        case heroUnit
        /// Fraunces 34/40, 500.
        case largeTitle
        /// Fraunces 24/30, 500.
        case sectionHeading
        /// Schibsted Grotesk 28, 700. Prominent sheet and action-card headings.
        case sheetHeading
        /// Fraunces 20, 500. Money in rows.
        case rowMoney
        /// Fraunces 15, 500. The "Ks" beside money in rows.
        case rowUnit
        /// Fraunces 17, 500. Money inside a sentence or a compact row.
        case inlineMoney
        /// Schibsted Grotesk 17/24, 400.
        case body
        /// Schibsted Grotesk 17, 500. Text buttons and links.
        case bodyMedium
        /// Schibsted Grotesk 17, 600. Buttons, nav titles.
        case bodyStrong
        /// Schibsted Grotesk 15/20, 400.
        case secondary
        /// Schibsted Grotesk 15, 500.
        case secondaryMedium
        /// Schibsted Grotesk 15, 600. Selected chips and segments.
        case secondaryStrong
        /// Geist Mono 12, 500, tracking 0.08em, uppercase.
        case monoLabel
        /// Schibsted Grotesk 12, 500. Tab bar labels.
        case caption
        /// Schibsted Grotesk 12, 600.
        case captionStrong
        /// Schibsted Grotesk 24. Keypad digits.
        case keypad

        var size: CGFloat {
            switch self {
            case .heroMoney: 64
            case .largeTitle: 34
            case .heroUnit, .sectionHeading, .keypad: 24
            case .sheetHeading: 28
            case .rowMoney: 20
            case .body, .bodyMedium, .bodyStrong, .inlineMoney: 17
            case .rowUnit, .secondary, .secondaryMedium, .secondaryStrong: 15
            case .monoLabel, .caption, .captionStrong: 12
            }
        }

        var weight: Weight {
            switch self {
            case .body, .secondary, .keypad: .regular
            case .bodyStrong, .secondaryStrong, .captionStrong: .semibold
            case .sheetHeading: .bold
            default: .medium
            }
        }

        var family: Family {
            switch self {
            case .heroMoney, .heroUnit, .largeTitle, .sectionHeading, .rowMoney, .rowUnit, .inlineMoney: .display
            case .monoLabel: .mono
            default: .body
            }
        }

        /// The Dynamic Type curve this style follows.
        var relativeTo: SwiftUI.Font.TextStyle {
            switch self {
            case .heroMoney, .largeTitle: .largeTitle
            case .heroUnit, .sectionHeading, .sheetHeading, .keypad: .title2
            case .rowMoney: .title3
            case .body, .bodyMedium, .bodyStrong, .inlineMoney: .body
            case .rowUnit, .secondary, .secondaryMedium, .secondaryStrong: .subheadline
            case .monoLabel, .caption, .captionStrong: .caption
            }
        }

        /// Letter spacing in points at the base size.
        var tracking: CGFloat {
            switch self {
            case .heroMoney, .largeTitle: -0.02 * size
            case .sectionHeading: -0.01 * size
            case .sheetHeading: -0.035 * size
            case .monoLabel: 0.08 * size
            default: 0
            }
        }

        /// Extra space between wrapped lines, from the design line heights.
        var lineSpacing: CGFloat {
            switch self {
            case .body: 3
            case .secondary: 2
            default: 0
            }
        }

        var defaultColor: SwiftUI.Color {
            switch self {
            case .secondary, .monoLabel, .heroUnit, .rowUnit: PP.Color.muted
            default: PP.Color.ink
            }
        }
    }

    enum Family { case display, body, mono, burmese }

    enum Weight {
        case regular, medium, semibold, bold

        var font: SwiftUI.Font.Weight {
            switch self {
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            case .bold: .bold
            }
        }

        var ui: UIFont.Weight {
            switch self {
            case .regular: .regular
            case .medium: .medium
            case .semibold: .semibold
            case .bold: .bold
            }
        }
    }

    // MARK: Fonts

    /// Custom families with a system fallback.
    ///
    /// The font files live in `PocketPeek/Resources/Fonts/` and are registered at launch. A family whose
    /// file is missing falls back to the closest system design (serif, default, monospaced), so dropping
    /// `Fraunces`, `Schibsted Grotesk` or `Geist Mono` `.ttf`/`.otf` files into that folder and running
    /// `scripts/generate-project.rb` is all it takes: no code change.
    enum Font {
        /// Registers every `.ttf` and `.otf` in the bundle. Safe to call more than once.
        static func registerBundledFonts() {
            guard !registered else { return }
            registered = true
            var urls: [URL] = []
            for ext in ["ttf", "otf"] {
                urls += Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: "Fonts") ?? []
                urls += Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? []
            }
            for url in urls { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }

        /// The font for a text style.
        /// - Parameters:
        ///   - burmese: use Padauk (pass `true` when the app language is "my" or the text is Burmese).
        ///   - typeSize: the view's `dynamicTypeSize`, so the system fallback scales with it too.
        static func font(_ style: TextStyle, burmese: Bool = false, typeSize: DynamicTypeSize? = nil) -> SwiftUI.Font {
            let family: Family = burmese ? .burmese : style.family
            if let face = face(family, weight: style.weight) {
                let font = SwiftUI.Font.custom(face.name, size: style.size, relativeTo: style.relativeTo)
                return face.exact ? font : font.weight(style.weight.font)
            }
            // A Burmese face that is missing falls back through the style's own family to the system font,
            // which carries Myanmar glyphs.
            if burmese, let face = face(style.family, weight: style.weight) {
                return .custom(face.name, size: style.size, relativeTo: style.relativeTo)
            }
            let design: SwiftUI.Font.Design
            switch style.family {
            case .display: design = .serif
            case .mono: design = .monospaced
            default: design = .default
            }
            return .system(size: scaled(style.size, relativeTo: style.relativeTo, typeSize: typeSize),
                           weight: style.weight.font, design: design)
        }

        static func heroMoney(burmese: Bool = false) -> SwiftUI.Font { font(.heroMoney, burmese: burmese) }
        static func largeTitle(burmese: Bool = false) -> SwiftUI.Font { font(.largeTitle, burmese: burmese) }
        static func sectionHeading(burmese: Bool = false) -> SwiftUI.Font { font(.sectionHeading, burmese: burmese) }
        static func rowMoney(burmese: Bool = false) -> SwiftUI.Font { font(.rowMoney, burmese: burmese) }
        static func body(burmese: Bool = false) -> SwiftUI.Font { font(.body, burmese: burmese) }
        static func bodyStrong(burmese: Bool = false) -> SwiftUI.Font { font(.bodyStrong, burmese: burmese) }
        static func secondary(burmese: Bool = false) -> SwiftUI.Font { font(.secondary, burmese: burmese) }
        static func monoLabel(burmese: Bool = false) -> SwiftUI.Font { font(.monoLabel, burmese: burmese) }

        /// True when the custom family for this role is registered (false means the system fallback is in use).
        static func isCustom(_ family: Family) -> Bool { face(family, weight: .regular) != nil }

        /// A base size scaled for Dynamic Type, for the rare fixed dimension that must grow with text.
        static func scaled(_ size: CGFloat, relativeTo style: SwiftUI.Font.TextStyle = .body,
                           typeSize: DynamicTypeSize? = nil) -> CGFloat {
            let metrics = UIFontMetrics(forTextStyle: uiTextStyle(style))
            guard let typeSize else { return metrics.scaledValue(for: size) }
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
            return metrics.scaledValue(for: size, compatibleWith: traits)
        }

        // MARK: Face lookup

        private static var registered = false
        private static var cache: [String: (name: String, exact: Bool)?] = [:]
        private static let lock = NSLock()

        private static func familyPrefix(_ family: Family) -> String {
            switch family {
            case .display: "Fraunces"
            case .body: "Schibsted Grotesk"
            case .mono: "Geist Mono"
            case .burmese: "Padauk"
            }
        }

        /// The registered upright face closest to the wanted weight. `exact` is false for a variable font
        /// that exposes one face, where the weight is then applied on top.
        private static func face(_ family: Family, weight: Weight) -> (name: String, exact: Bool)? {
            let key = "\(family)-\(weight)"
            lock.lock(); defer { lock.unlock() }
            if let cached = cache[key] { return cached }
            let prefix = familyPrefix(family)
            var best: (name: String, distance: CGFloat)?
            for familyName in UIFont.familyNames where familyName.hasPrefix(prefix) {
                for name in UIFont.fontNames(forFamilyName: familyName) {
                    guard let font = UIFont(name: name, size: 17) else { continue }
                    let descriptor = font.fontDescriptor
                    if descriptor.symbolicTraits.contains(.traitItalic) { continue }
                    let traits = descriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
                    let value = (traits?[.weight] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
                    let distance = abs(value - weight.ui.rawValue)
                    if best == nil || distance < (best?.distance ?? .infinity) { best = (name, distance) }
                }
            }
            let result = best.map { (name: $0.name, exact: $0.distance < 0.08) }
            cache[key] = result
            return result
        }

        private static func uiTextStyle(_ style: SwiftUI.Font.TextStyle) -> UIFont.TextStyle {
            switch style {
            case .largeTitle: .largeTitle
            case .title: .title1
            case .title2: .title2
            case .title3: .title3
            case .headline: .headline
            case .subheadline: .subheadline
            case .callout: .callout
            case .footnote: .footnote
            case .caption: .caption1
            case .caption2: .caption2
            default: .body
            }
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }
}

extension Locale {
    /// True when the app is showing Burmese (the root sets the locale from `store.language`).
    var isBurmese: Bool { language.languageCode?.identifier == "my" }
}

extension String {
    /// True when the text holds Myanmar script, which needs Padauk and taller lines.
    var hasMyanmarScript: Bool { unicodeScalars.contains { (0x1000...0x109F).contains($0.value) } }
}

/// Applies a Pocket Peek text style: font, tracking, line spacing, case and colour.
struct PPTextModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale
    let style: PP.TextStyle
    let color: Color?
    let burmese: Bool?

    func body(content: Content) -> some View {
        let useBurmese = burmese ?? locale.isBurmese
        content
            .font(PP.Font.font(style, burmese: useBurmese, typeSize: typeSize))
            .tracking(useBurmese ? 0 : style.tracking)
            // Burmese stacks marks above and below the line: give wrapped lines room.
            .lineSpacing(useBurmese ? max(4, style.lineSpacing + 3) : style.lineSpacing)
            .textCase(style == .monoLabel ? .uppercase : nil)
            .foregroundStyle(color ?? style.defaultColor)
    }
}

extension View {
    /// Styles text with a Pocket Peek text style. It scales with Dynamic Type and switches to Padauk when the
    /// app language is Burmese. Pass `burmese: true` to force Padauk for user text that holds Myanmar script.
    func ppText(_ style: PP.TextStyle, color: Color? = nil, burmese: Bool? = nil) -> some View {
        modifier(PPTextModifier(style: style, color: color, burmese: burmese))
    }
}

#Preview("Type scale") {
    ScrollView {
        VStack(alignment: .leading, spacing: 12) {
            Text("412,500").ppText(.heroMoney)
            Text("Overview").ppText(.largeTitle)
            Text("Recent").ppText(.sectionHeading)
            Text("24,800").ppText(.rowMoney)
            Text("Lunch at Shwe Li").ppText(.body)
            Text("Save expense").ppText(.bodyStrong)
            Text("Food · Today").ppText(.secondary)
            Text("Left this month").ppText(.monoLabel)
            Text("မိသားစုအတွက် အိမ်သုံးပစ္စည်းများ").ppText(.body, burmese: true)
        }
        .padding(20)
    }
    .background(PP.Color.paper)
}
