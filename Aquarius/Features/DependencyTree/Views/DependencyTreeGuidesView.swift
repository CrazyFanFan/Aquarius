import SwiftUI

struct DependencyTreeGuidesView: View {
    nonisolated static let levelIndent: CGFloat = 22
    nonisolated static let disclosureWidth: CGFloat = 28
    nonisolated static let rowHeight: CGFloat = 32
    nonisolated static let contentSpacing: CGFloat = 6
    private static let indicatorCenter: CGFloat = disclosureWidth / 2

    let guides: [DependencyTreeGuide]

    nonisolated static func contentInset(depth: Int, ignoresDepth: Bool) -> CGFloat {
        CGFloat(ignoresDepth ? min(depth, 1) : depth) * levelIndent
    }

    var body: some View {
        Canvas { context, size in
            let middle = size.height / 2

            for guide in guides {
                let x = CGFloat(guide.level) * Self.levelIndent + Self.indicatorCenter
                let branchEnd = CGFloat(guide.level + 1) * Self.levelIndent
                    + (guide.branchesToLeaf ? Self.disclosureWidth + Self.contentSpacing : Self.indicatorCenter - 6) - 3
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))

                switch guide.extent {
                case .through, .tee:
                    path.addLine(to: CGPoint(x: x, y: size.height))
                case .elbow:
                    path.addLine(to: CGPoint(x: x, y: middle - 4))
                    path.addQuadCurve(
                        to: CGPoint(x: x + 4, y: middle),
                        control: CGPoint(x: x, y: middle)
                    )
                }

                if guide.extent != .through {
                    path.move(to: CGPoint(x: guide.extent == .elbow ? x + 4 : x, y: middle))
                    path.addLine(to: CGPoint(x: branchEnd, y: middle))
                }

                context.stroke(
                    path,
                    with: .color(Color.secondary.opacity(0.28)),
                    style: StrokeStyle(lineWidth: 1, lineCap: .round)
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
