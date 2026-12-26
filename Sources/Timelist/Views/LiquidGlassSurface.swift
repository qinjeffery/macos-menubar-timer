import SwiftUI

struct LiquidGlassSurface<S: InsettableShape>: View {
    let shape: S
    let isDark: Bool
    var strength: CGFloat = 1.0
    var contrast: CGFloat = 1.0

    @Environment(\.accessibilityReduceTransparency) private var accessibilityReduceTransparency

    private var clampedStrength: CGFloat {
        max(0.40, min(strength, 1.60))
    }

    private var clampedContrast: CGFloat {
        max(0.35, min(contrast, 1.25))
    }

    private var tint: Color {
        let darkOpacity = (0.24 + 0.09 * clampedStrength) + (0.18 * clampedContrast)
        let lightOpacity = (0.22 + 0.07 * clampedStrength) + (0.20 * clampedContrast)

        return isDark
            ? Color.black.opacity(min(0.64, darkOpacity))
            : Color.white.opacity(min(0.58, lightOpacity))
    }

    private var separationPlate: Color {
        let darkOpacity = (0.18 + 0.06 * clampedStrength) + (0.26 * clampedContrast)
        let lightOpacity = (0.30 + 0.08 * clampedStrength) + (0.30 * clampedContrast)

        return isDark
            ? Color.black.opacity(min(0.60, darkOpacity))
            : Color.white.opacity(min(0.68, lightOpacity))
    }

    private var reducedTransparencyFill: Color {
        isDark ? Color(white: 0.08).opacity(0.97) : Color.white.opacity(0.95)
    }

    var body: some View {
        if accessibilityReduceTransparency {
            shape
                .fill(reducedTransparencyFill)
                .overlay(outline)
        } else {
#if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                shape
                    .fill(separationPlate)
                    .glassEffect(.regular.tint(tint), in: shape)
                    .overlay(outline)
                    .environment(\.colorScheme, isDark ? .dark : .light)
            } else {
                legacySurface
            }
#else
            legacySurface
#endif
        }
    }

    private var legacySurface: some View {
        shape
            .fill(separationPlate)
            .background(.ultraThinMaterial, in: shape)
            .overlay(outline)
            .environment(\.colorScheme, isDark ? .dark : .light)
    }

    private var outline: some View {
        shape
            .strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(isDark ? 0.28 : 0.64), location: 0),
                        .init(color: .white.opacity(isDark ? 0.12 : 0.24), location: 0.42),
                        .init(color: .black.opacity(isDark ? 0.18 : 0.12), location: 0.72),
                        .init(color: .white.opacity(isDark ? 0.16 : 0.34), location: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isDark ? 0.65 : 0.75
            )
            .allowsHitTesting(false)
    }
}
