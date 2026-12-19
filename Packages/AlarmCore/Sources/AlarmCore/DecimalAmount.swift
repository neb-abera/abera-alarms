import Foundation

/// A number typed with a decimal point, such as 1.5 hours. Neb found on
/// 2026-12-15 that no hours field took a decimal. The field shows the
/// decimal mark of the phone's region, and a paste with either mark works.
public enum DecimalAmount {
    /// Digits before the mark, and after it.
    public static let wholeDigits = 6
    public static let fractionDigits = 2

    /// The text as the field should show it: digits and one decimal mark,
    /// written as the region's. "1.5 hours" pasted keeps "1.5", and a mark
    /// typed first reads "0.".
    public static func clean(_ typed: String, locale: Locale = .current) -> String {
        let mark = locale.decimalSeparator ?? "."
        var whole = ""
        var fraction: String?
        for character in typed {
            if character.isASCII, character.isWholeNumber {
                if var digits = fraction {
                    if digits.count < fractionDigits { digits.append(character) }
                    fraction = digits
                } else if whole.count < wholeDigits {
                    whole.append(character)
                }
            } else if fraction == nil, character == "." || character == "," || String(character) == mark {
                fraction = ""
            }
        }
        guard let fraction else { return whole }
        return (whole.isEmpty ? "0" : whole) + mark + fraction
    }

    /// The number the text holds. Empty is 0.
    public static func value(_ text: String, locale: Locale = .current) -> Double {
        let mark = locale.decimalSeparator ?? "."
        var plain = clean(text, locale: locale).replacingOccurrences(of: mark, with: ".")
        if plain.hasSuffix(".") { plain.removeLast() }
        return Double(plain) ?? 0
    }

    /// The number as the field shows it: "1.5" or "1,5", "2", or empty for 0.
    public static func text(_ value: Double, locale: Locale = .current) -> String {
        guard value > 0, value.isFinite else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = fractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// `amount` times `unit`, rounded to a whole number, 0 to Int.max.
    static func whole(_ amount: Double, times unit: Int) -> Int {
        let product = (amount * Double(unit)).rounded()
        guard product.isFinite, product < Double(Int.max) else { return amount < 0 ? 0 : .max }
        return max(0, Int(product))
    }
}
