import AppKit
import CoreText
import SwiftUI

enum BrandTheme {
    private static func dynamicColor(
        light: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let c = isDark ? dark : light
                return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
            }
        )
    }

    static let cobalt = dynamicColor(
        light: (0.047, 0.271, 0.651, 1.0),   // #0c45a6
        dark: (0.310, 0.561, 1.000, 1.0)     // #4f8fff
    )

    static let cobaltHover = dynamicColor(
        light: (0.035, 0.220, 0.545, 1.0),
        dark: (0.380, 0.616, 1.000, 1.0)
    )

    static let emerald = dynamicColor(
        light: (0.043, 0.361, 0.196, 1.0),   // #0b5c32
        dark: (0.204, 0.827, 0.600, 1.0)     // #34d399
    )

    static let emeraldSurface = dynamicColor(
        light: (0.906, 0.965, 0.929, 1.0),   // #e7f6ed
        dark: (0.043, 0.361, 0.196, 0.24)
    )

    static let amber = dynamicColor(
        light: (0.541, 0.231, 0.031, 1.0),   // #8a3b08
        dark: (0.984, 0.749, 0.141, 1.0)     // #fbbf24
    )

    static let amberSurface = dynamicColor(
        light: (1.000, 0.945, 0.894, 1.0),   // #fff1e4
        dark: (0.761, 0.255, 0.047, 0.22)
    )

    static let amberBar = dynamicColor(
        light: (0.761, 0.255, 0.047, 1.0),   // #c2410c
        dark: (0.961, 0.620, 0.043, 1.0)
    )

    static let canvasBackground = dynamicColor(
        light: (0.957, 0.961, 0.969, 1.0),   // #f4f5f7
        dark: (0.114, 0.122, 0.141, 1.0)     // #1d1f24
    )

    static let barBackground = dynamicColor(
        light: (0.965, 0.969, 0.976, 1.0),   // #f6f7f9
        dark: (0.133, 0.141, 0.165, 1.0)     // #22242a
    )

    static let cardBackground = dynamicColor(
        light: (1.000, 1.000, 1.000, 1.0),   // #ffffff
        dark: (0.157, 0.169, 0.196, 1.0)     // #282b32
    )

    static let cardBorder = dynamicColor(
        light: (0.067, 0.082, 0.114, 0.085),
        dark: (1.000, 1.000, 1.000, 0.095)
    )

    static let trackBackground = dynamicColor(
        light: (0.902, 0.914, 0.941, 1.0),   // #e6e9f0
        dark: (1.000, 1.000, 1.000, 0.11)
    )

    static let inkPrimary = dynamicColor(
        light: (0.067, 0.082, 0.114, 1.0),   // #11151d
        dark: (0.961, 0.969, 0.980, 1.0)
    )

    static let inkSecondary = dynamicColor(
        light: (0.294, 0.333, 0.400, 1.0),   // #4b5566
        dark: (0.647, 0.686, 0.749, 1.0)
    )

    static let secondaryButtonBackground = dynamicColor(
        light: (1.000, 1.000, 1.000, 1.0),
        dark: (1.000, 1.000, 1.000, 0.06)
    )

    static let secondaryButtonBorder = dynamicColor(
        light: (0.067, 0.082, 0.114, 0.14),
        dark: (1.000, 1.000, 1.000, 0.15)
    )

    static let pixelFontPostScriptName = "GeistPixel-Regular"

    @MainActor
    private static var fontsRegistered = false

    @MainActor
    static func registerFonts() {
        guard !fontsRegistered else { return }
        fontsRegistered = true

        let candidates: [URL?] = [
            Bundle.main.url(forResource: "GeistPixel", withExtension: "ttf", subdirectory: "Fonts"),
            Bundle.main.url(forResource: "GeistPixel", withExtension: "ttf"),
        ]

        for case let url? in candidates {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func pixelFont(size: CGFloat) -> Font {
        if NSFont(name: pixelFontPostScriptName, size: size) != nil {
            return .custom(pixelFontPostScriptName, size: size)
        }
        return .system(size: size, weight: .medium, design: .monospaced)
    }
}

struct BrandWordmarkView: View {
    var size: CGFloat = 17

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.16) {
            Text("NTFS")
                .font(.system(size: size, weight: .semibold))
                .tracking(-size * 0.03)
                .foregroundStyle(BrandTheme.inkPrimary)

            Text("Magic")
                .font(BrandTheme.pixelFont(size: size * 1.03))
                .tracking(-size * 0.015)
                .foregroundStyle(BrandTheme.cobalt)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("NTFS Magic")
    }
}

struct BrandPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(configuration.isPressed ? BrandTheme.cobaltHover : BrandTheme.cobalt)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct BrandSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(BrandTheme.inkPrimary)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(BrandTheme.secondaryButtonBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(BrandTheme.secondaryButtonBorder, lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1.0) : 0.42)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
