import SwiftUI

enum PulseTheme {
    static let bg = Color(red: 5/255, green: 5/255, blue: 7/255)
    static let red = Color(red: 215/255, green: 25/255, blue: 33/255)
    static let redBright = Color(red: 255/255, green: 77/255, blue: 85/255)
    static let amber = Color(red: 251/255, green: 191/255, blue: 36/255)
    static let emerald = Color(red: 52/255, green: 211/255, blue: 153/255)
    static let sky = Color(red: 125/255, green: 211/255, blue: 252/255)

    static func markForeground(_ val: String) -> Color {
        let v = val.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.hasPrefix("5") { return emerald }
        if v.hasPrefix("4") { return sky }
        if v.hasPrefix("3") { return amber }
        if v.hasPrefix("2") || v.hasPrefix("1") { return Color(red: 1.0, green: 0.42, blue: 0.45) }
        return Color.white.opacity(0.48)
    }

    static func markBackground(_ val: String) -> Color {
        let v = val.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.hasPrefix("5") { return Color(red: 16/255, green: 185/255, blue: 129/255).opacity(0.20) }
        if v.hasPrefix("4") { return Color(red: 14/255, green: 165/255, blue: 233/255).opacity(0.18) }
        if v.hasPrefix("3") { return Color(red: 245/255, green: 158/255, blue: 11/255).opacity(0.20) }
        if v.hasPrefix("2") || v.hasPrefix("1") { return red.opacity(0.26) }
        return Color.white.opacity(0.05)
    }

    static func markBorder(_ val: String) -> Color {
        let v = val.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.hasPrefix("5") { return emerald.opacity(0.40) }
        if v.hasPrefix("4") { return sky.opacity(0.35) }
        if v.hasPrefix("3") { return amber.opacity(0.40) }
        if v.hasPrefix("2") || v.hasPrefix("1") { return red.opacity(0.55) }
        return Color.white.opacity(0.12)
    }

    static func avgColor(_ avg: Double?) -> Color {
        guard let avg else { return Color.white.opacity(0.55) }
        if avg >= 4.5 { return emerald }
        if avg >= 3.5 { return sky }
        if avg >= 2.5 { return amber }
        return redBright
    }
}

struct LiquidGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    var tint: Color? = nil
    var borderColor: Color = Color.white.opacity(0.12)
    var glowColor: Color? = nil

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    (tint ?? Color.white).opacity(tint == nil ? 0.085 : 0.22),
                                    (tint ?? Color.white).opacity(tint == nil ? 0.025 : 0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                }
            )
            .shadow(color: (glowColor ?? Color.black).opacity(glowColor == nil ? 0.45 : 0.24), radius: glowColor == nil ? 16 : 18, y: glowColor == nil ? 8 : 0)
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat = 24) -> some View {
        modifier(LiquidGlassModifier(cornerRadius: cornerRadius))
    }

    func liquidGlassLive(cornerRadius: CGFloat = 24) -> some View {
        modifier(LiquidGlassModifier(
            cornerRadius: cornerRadius,
            tint: PulseTheme.red,
            borderColor: PulseTheme.red.opacity(0.78),
            glowColor: PulseTheme.red
        ))
    }

    func liquidGlassBreak(cornerRadius: CGFloat = 24) -> some View {
        modifier(LiquidGlassModifier(
            cornerRadius: cornerRadius,
            tint: PulseTheme.amber,
            borderColor: PulseTheme.amber.opacity(0.45)
        ))
    }

    func liquidGlassBright(cornerRadius: CGFloat = 20) -> some View {
        self
            .foregroundColor(PulseTheme.bg)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.96), Color(white: 0.91)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .shadow(color: Color.white.opacity(0.12), radius: 14, y: 6)
    }
}

struct DotMatrixView: View {
    let value: String
    var dotSize: CGFloat = 4.5
    var gap: CGFloat = 2.5
    var color: Color = .white
    var dimColor: Color = Color.white.opacity(0.09)

    private static let glyphs: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["01110", "10000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
        ":": ["00000", "00100", "00100", "00000", "00100", "00100", "00000"],
        ".": ["00000", "00000", "00000", "00000", "00000", "01100", "01100"],
        "-": ["00000", "00000", "00000", "11111", "00000", "00000", "00000"],
    ]

    var body: some View {
        let chars = Array(value)
        let step = dotSize + gap
        let charWidth = 5 * step
        let charGap = step * 1.35
        let totalWidth = CGFloat(chars.count) * charWidth + CGFloat(max(0, chars.count - 1)) * charGap
        let totalHeight = 7 * step

        Canvas { context, _ in
            for (cIdx, ch) in chars.enumerated() {
                let grid = Self.glyphs[ch] ?? Self.glyphs["-"]!
                let offsetX = CGFloat(cIdx) * (charWidth + charGap)
                for (rIdx, row) in grid.enumerated() {
                    for (bIdx, bit) in row.enumerated() {
                        let rect = CGRect(
                            x: offsetX + CGFloat(bIdx) * step,
                            y: CGFloat(rIdx) * step,
                            width: dotSize,
                            height: dotSize
                        )
                        context.fill(Path(ellipseIn: rect), with: .color(bit == "1" ? color : dimColor))
                    }
                }
            }
        }
        .frame(width: totalWidth, height: totalHeight)
    }
}
