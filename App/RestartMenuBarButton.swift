import SwiftUI

/// Emergency recovery button in Settings that restarts `MenuBarAgent` and `ControlCenter`.
struct RestartMenuBarButton: View {
    let size: CGFloat
    let action: () -> Void
    @State private var isConfirming = false

    var body: some View {
        Button {
            isConfirming = true
        } label: {
            SkullAndCrossbonesIcon()
                .frame(width: size * 0.68, height: size * 0.68)
                .frame(width: size, height: size)
        }
        .buttonStyle(DarkSquareButtonStyle())
        .accessibilityLabel("Restart Menu Bar")
        .help("Restart Menu Bar")
        .alert("Restart the menu bar?", isPresented: $isConfirming) {
            Button("Restart Menu Bar", role: .destructive, action: action)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Use this only if macOS stops hiding or showing icons. "
                    + "The menu bar will briefly disappear while macOS restarts it.",
            )
        }
    }
}

private struct DarkSquareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(white: configuration.isPressed ? 0.22 : 0.1)),
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5),
            )
    }
}

private struct SkullAndCrossbonesIcon: View {
    var body: some View {
        Canvas { context, size in
            let scaleX = size.width / 24
            let scaleY = size.height / 24
            func point(_ coordX: CGFloat, _ coordY: CGFloat) -> CGPoint {
                CGPoint(x: coordX * scaleX, y: coordY * scaleY)
            }
            let boneWidth = 2.0 * min(scaleX, scaleY)
            let knobRadius = 1.35 * min(scaleX, scaleY)

            // Crossed bones behind and below the skull.
            let bones: [(CGPoint, CGPoint)] = [
                (point(3.5, 14.5), point(20.5, 21.5)),
                (point(20.5, 14.5), point(3.5, 21.5)),
            ]
            for (start, end) in bones {
                var shaft = Path()
                shaft.move(to: start)
                shaft.addLine(to: end)
                context.stroke(shaft, with: .color(.white), style: StrokeStyle(lineWidth: boneWidth, lineCap: .round))

                let deltaX = end.x - start.x
                let deltaY = end.y - start.y
                let length = hypot(deltaX, deltaY)
                let perpX = -deltaY / length * (knobRadius * 0.85)
                let perpY = deltaX / length * (knobRadius * 0.85)
                for tip in [start, end] {
                    for sign in [-1.0, 1.0] {
                        let center = CGPoint(x: tip.x + perpX * sign, y: tip.y + perpY * sign)
                        let rect = CGRect(
                            x: center.x - knobRadius,
                            y: center.y - knobRadius,
                            width: knobRadius * 2,
                            height: knobRadius * 2,
                        )
                        context.fill(Path(ellipseIn: rect), with: .color(.white))
                    }
                }
            }

            // Skull silhouette (cranium + jaw).
            var cranium = Path()
            cranium.addEllipse(in: CGRect(x: 6 * scaleX, y: 1.5 * scaleY, width: 12 * scaleX, height: 10.5 * scaleY))
            context.fill(cranium, with: .color(.white))

            let jaw = Path(
                roundedRect: CGRect(x: 8.4 * scaleX, y: 9.8 * scaleY, width: 7.2 * scaleX, height: 4.7 * scaleY),
                cornerRadius: 1.4 * min(scaleX, scaleY),
            )
            context.fill(jaw, with: .color(.white))

            // Cutouts for eyes, nose, and teeth punch through to the button background.
            context.blendMode = .destinationOut
            let leftEye = Path(ellipseIn: CGRect(
                x: 8.1 * scaleX, y: 5.5 * scaleY, width: 2.7 * scaleX, height: 2.8 * scaleY,
            ))
            let rightEye = Path(ellipseIn: CGRect(
                x: 13.2 * scaleX, y: 5.5 * scaleY, width: 2.7 * scaleX, height: 2.8 * scaleY,
            ))
            context.fill(leftEye, with: .color(.black))
            context.fill(rightEye, with: .color(.black))

            var nose = Path()
            nose.move(to: point(12, 8.7))
            nose.addLine(to: point(11.1, 10.5))
            nose.addLine(to: point(12.9, 10.5))
            nose.closeSubpath()
            context.fill(nose, with: .color(.black))

            let toothWidth = 0.85 * scaleX
            for toothX in [10.4, 12.0, 13.6] {
                var slit = Path()
                slit.move(to: point(toothX, 12.4))
                slit.addLine(to: point(toothX, 14.7))
                context.stroke(slit, with: .color(.black), lineWidth: toothWidth)
            }
        }
        .compositingGroup()
        .accessibilityHidden(true)
    }
}
