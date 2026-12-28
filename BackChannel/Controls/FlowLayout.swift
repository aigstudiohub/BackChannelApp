import SwiftUI

/// Places views next to each other, and starts a new line when one is full.
nonisolated struct FlowLayout: Layout {
	var spacing: CGFloat = 8

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
		let arrangement = arrange(subviews, width: proposal.width ?? .infinity)
		return arrangement.size
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
		let arrangement = arrange(subviews, width: bounds.width)
		for (index, frame) in arrangement.frames.enumerated() {
			let origin = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
			subviews[index].place(at: origin, proposal: ProposedViewSize(frame.size))
		}
	}

	private struct Arrangement {
		var frames: [CGRect] = []
		var size = CGSize.zero
	}

	private func arrange(_ subviews: Subviews, width: CGFloat) -> Arrangement {
		var arrangement = Arrangement()
		var nextX: CGFloat = 0
		var lineY: CGFloat = 0
		var lineHeight: CGFloat = 0
		for subview in subviews {
			var size = subview.sizeThatFits(.unspecified)
			size.width = min(size.width, width)
			if nextX > 0, nextX + size.width > width {
				nextX = 0
				lineY += lineHeight + spacing
				lineHeight = 0
			}
			arrangement.frames.append(CGRect(origin: CGPoint(x: nextX, y: lineY), size: size))
			arrangement.size.width = max(arrangement.size.width, nextX + size.width)
			nextX += size.width + spacing
			lineHeight = max(lineHeight, size.height)
		}
		arrangement.size.height = lineY + lineHeight
		return arrangement
	}
}
