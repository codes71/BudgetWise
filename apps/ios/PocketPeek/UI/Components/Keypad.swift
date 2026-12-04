import SwiftUI
import PocketPeekCore

/// The custom number pad: digits, "000" and delete. It edits a string of plain digits, capped at `Finance.maxKyat`.
///
/// The bound string is always "" or plain Latin digits without leading zeros, so `Finance.parseKyat(digits)`
/// reads it directly (`nil` while empty). Show it with `store.money(Keypad.amount(digits) ?? 0)`.
/// Long-press delete clears the amount.
struct Keypad: View {
    @Environment(\.locale) private var locale
    @Binding private var digits: String
    private let maximum: Int64
    private let myanmarDigits: Bool

    /// - Parameters:
    ///   - maximum: the largest amount that can be typed.
    ///   - myanmarDigits: draw the key labels in Myanmar digits (pass `store.myanmarDigits`).
    init(digits: Binding<String>, maximum: Int64 = Finance.maxKyat, myanmarDigits: Bool = false) {
        _digits = digits
        self.maximum = maximum
        self.myanmarDigits = myanmarDigits
    }

    /// The amount the digit string stands for, or `nil` when it is empty or zero.
    static func amount(_ digits: String) -> Int64? { Finance.parseKyat(digits) }

    /// A digit string for a stored amount ("" for zero or less), to start editing from an existing value.
    static func digits(for amount: Int64) -> String { amount > 0 ? String(min(amount, Finance.maxKyat)) : "" }

    /// Applies one key ("0"..."9" or "000") and returns the new digit string. A key that would pass the
    /// maximum, or a leading zero, leaves the string unchanged.
    static func appending(_ key: String, to digits: String, maximum: Int64 = Finance.maxKyat) -> String {
        let current = normalized(digits)
        guard key.allSatisfy({ ("0"..."9").contains($0) }), !key.isEmpty else { return current }
        if current.isEmpty, key.allSatisfy({ $0 == "0" }) { return current }
        let candidate = current + key
        guard candidate.count <= 19, let value = Int64(candidate), value <= maximum else { return current }
        return candidate
    }

    /// Plain Latin digits for anything `Finance.parseKyat` accepts (grouped, Myanmar digits, with "Ks").
    static func normalized(_ text: String) -> String {
        if text.isEmpty || text.allSatisfy({ ("0"..."9").contains($0) }) {
            let trimmed = text.drop { $0 == "0" }
            return String(trimmed)
        }
        return Finance.parseKyat(text, allowZero: true).map { $0 > 0 ? String($0) : "" } ?? ""
    }

    private let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["000", "0", "delete"]]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { key in
                        if key == "delete" { deleteKey } else { digitKey(key) }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: PP.Radius.card, topTrailingRadius: PP.Radius.card, style: .continuous)
                .fill(PP.Color.paperDeep)
                .ignoresSafeArea(edges: .bottom)
        }
        .sensoryFeedback(.selection, trigger: digits)
        // Keys stay one size: the amount above them is what grows with text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func label(_ key: String) -> String {
        guard myanmarDigits else { return key }
        return String(key.unicodeScalars.map { scalar -> Character in
            (48...57).contains(scalar.value) ? Character(UnicodeScalar(scalar.value - 48 + 0x1040)!) : Character(scalar)
        })
    }

    private func digitKey(_ key: String) -> some View {
        Button {
            digits = Self.appending(key, to: digits, maximum: maximum)
        } label: {
            Text(label(key))
                .ppText(.keypad, burmese: myanmarDigits ? true : nil)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(key == "000" ? Color.clear : PP.Color.card,
                            in: RoundedRectangle(cornerRadius: PP.Radius.input, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(KeypadKeyStyle())
        .accessibilityLabel(key)
    }

    private var deleteKey: some View {
        Image(systemName: "delete.left")
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(PP.Color.ink)
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
            .onTapGesture { digits = String(Self.normalized(digits).dropLast()) }
            .onLongPressGesture(minimumDuration: 0.5) { digits = "" }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(locale.isBurmese ? "ဖျက်မည်" : "Delete")
            .accessibilityHint(locale.isBurmese ? "ဖိထားလျှင် အားလုံးဖျက်မည်" : "Touch and hold to clear")
            .accessibilityAction { digits = String(Self.normalized(digits).dropLast()) }
            .accessibilityAction(named: Text(locale.isBurmese ? "အားလုံးဖျက်မည်" : "Clear")) { digits = "" }
    }
}

private struct KeypadKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

#Preview {
    struct Demo: View {
        @State private var digits = "3500"
        var body: some View {
            VStack(spacing: 0) {
                Spacer()
                MoneyText(Finance.formatKyat(Keypad.amount(digits) ?? 0), variant: .hero).padding(20)
                Keypad(digits: $digits)
            }
            .background(PP.Color.paper)
        }
    }
    return Demo()
}
