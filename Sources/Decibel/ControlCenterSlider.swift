import SwiftUI

/// A macOS Control Center-inspired capsule pill slider with an integrated, subtle real-time
/// audio level meter and click/drag interaction.
struct ControlCenterSlider: View {
    var value: Float
    var range: ClosedRange<Float> = 0.0...1.0
    var meterLevel: Float = 0.0
    var isDimmed: Bool = false
    var isBoosted: Bool = false
    var isHighlighted: Bool = false
    var onEditingChanged: (Float) -> Void
    var onDoubleTap: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private var normalizedValue: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let clamped = max(range.lowerBound, min(range.upperBound, value))
        return CGFloat((clamped - range.lowerBound) / span)
    }

    private var unityMarkerFraction: CGFloat? {
        guard range.upperBound > 1.0 else { return nil }
        return CGFloat((1.0 - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = geo.size.height
            let minFillWidth = height
            let fillWidth = normalizedValue <= 0.001
                ? 0
                : max(minFillWidth, normalizedValue * width)
            let meterWidth = isDimmed ? 0 : CGFloat(max(0, min(1, meterLevel))) * fillWidth

            ZStack(alignment: .leading) {
                // Frosted track background
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.10))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )

                // Optional 100% unity tick when boost (>100%) is enabled
                if let unityFrac = unityMarkerFraction {
                    Rectangle()
                        .fill(Color.primary.opacity(0.22))
                        .frame(width: 1, height: height * 0.45)
                        .offset(x: unityFrac * width)
                }

                // Active volume pill fill
                if fillWidth > 0 {
                    Capsule(style: .continuous)
                        .fill(fillStyle)
                        .frame(width: fillWidth, height: height)
                        .overlay(alignment: .leading) {
                            // Live micro audio level meter inside the pill
                            if meterWidth > 2 {
                                Capsule(style: .continuous)
                                    .fill(meterGradient)
                                    .frame(width: meterWidth, height: height)
                                    .animation(.easeOut(duration: 0.08), value: meterLevel)
                            }
                        }
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(isDimmed ? 0.08 : 0.25), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(isDimmed ? 0.04 : 0.14), radius: 2, x: 0, y: 1)
                }

                // Subtle Control Center circular thumb cap on the right edge of the fill
                if fillWidth >= height {
                    Circle()
                        .fill(Color.white.opacity(isDimmed ? 0.45 : (isHighlighted ? 1.0 : 0.92)))
                        .frame(width: height - 6, height: height - 6)
                        .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
                        .offset(x: max(3, fillWidth - height + 3))
                        .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isHighlighted)
                }
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let fraction = Float(max(0, min(1, gesture.location.x / width)))
                        let rawValue = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
                        // Subtle magnetic snap near 100% when boost is enabled
                        let snapped: Float
                        if range.upperBound > 1.0 && abs(rawValue - 1.0) < 0.03 {
                            snapped = 1.0
                        } else {
                            snapped = rawValue
                        }
                        onEditingChanged(snapped)
                    }
            )
            .onTapGesture(count: 2) {
                onDoubleTap?()
            }
            .onHover { hovering in
                onHoverChanged?(hovering)
            }
        }
        .frame(height: 24)
    }

    private var fillStyle: AnyShapeStyle {
        if isDimmed {
            return AnyShapeStyle(Color.primary.opacity(0.22))
        }
        if isBoosted && value > 1.01 {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.white.opacity(0.92), Color.orange.opacity(0.85)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
        return AnyShapeStyle(Color.white.opacity(0.88))
    }

    private var meterGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color.accentColor.opacity(0.22),
                Color.accentColor.opacity(0.42)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
