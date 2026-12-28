import InkfoldCore
import SwiftUI

/// The tip that points at the Pen button. It sits over the page without blocking
/// it, so the first Pencil stroke writes instead of closing the tip.
struct DrawingTipView: View {
    let tip: DrawingTip
    let onDrawWithFinger: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tip.title)
                        .font(.subheadline.weight(.semibold))
                    Text(tip.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 14)
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: MarkupToolbar.minimumTarget, height: MarkupToolbar.minimumTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close tip")
            }
            Button(action: onDrawWithFinger) {
                Text(DrawingTip.actionTitle)
                    .font(.subheadline)
                    .frame(minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.leading, 16)
        .padding(.bottom, 14)
        .frame(width: 344, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, TipBubble.arrowHeight)
        .background(.regularMaterial, in: TipBubble())
        .overlay(TipBubble().stroke(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .accessibilityElement(children: .contain)
    }
}

/// A rounded box with an arrow on its top edge, under the middle of the Pen button.
struct TipBubble: Shape {
    static let arrowHeight: CGFloat = 8
    static let arrowCentre: CGFloat = 28

    func path(in rect: CGRect) -> Path {
        let box = CGRect(x: rect.minX, y: rect.minY + Self.arrowHeight, width: rect.width, height: rect.height - Self.arrowHeight)
        let middle = rect.minX + Self.arrowCentre
        var arrow = Path()
        arrow.move(to: CGPoint(x: middle - Self.arrowHeight, y: box.minY))
        arrow.addLine(to: CGPoint(x: middle, y: rect.minY))
        arrow.addLine(to: CGPoint(x: middle + Self.arrowHeight, y: box.minY))
        arrow.closeSubpath()
        return Path(roundedRect: box, cornerRadius: 14).union(arrow)
    }
}
