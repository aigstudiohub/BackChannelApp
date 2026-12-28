import SwiftUI

/// Everything above the first message except for the issue, folded into one line.
struct IntroductionRow: View {
	let introduction: ChatIntroduction
	let canEdit: Bool
	let onEdit: () -> Void
	@State private var isOpen = false

	private var update: BriefUpdate? {
		guard introduction.issueBlocks.isEmpty else { return introduction.rulesUpdate }
		return introduction.rulesUpdate ?? introduction.issueUpdate
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			HStack(spacing: 6) {
				disclosureButton
				Button(action: onEdit) {
					Image(systemName: "pencil")
						.accessibilityLabel("Edit Issue and Rules")
				}
				.buttonStyle(.plain)
				.foregroundStyle(.secondary)
				.disabled(!canEdit)
				.help("Edit Issue and Rules…")
				Spacer(minLength: 0)
			}

			if isOpen {
				MarkdownBlocksView(blocks: introduction.blocks)
					.padding(.leading, 18)
			}
		}
	}

	@ViewBuilder
	private var disclosureButton: some View {
		Button {
			withAnimation(.snappy(duration: 0.2)) { isOpen.toggle() }
		} label: {
			HStack(spacing: 8) {
				Image(systemName: "chevron.right")
					.font(.caption.weight(.semibold))
					.rotationEffect(.degrees(isOpen ? 90 : 0))
				Text("Introduction")
					.fontWeight(.medium)
					.fixedSize()
				if let update {
					UpdatedBadge(update: update)
				}
				// With the issue in a bubble right above, its first line here would only repeat it.
				if !isOpen, introduction.issueBlocks.isEmpty {
					Text(introduction.summary)
						.lineLimit(1)
						.foregroundStyle(.tertiary)
				}
			}
			.foregroundStyle(.secondary)
			.contentShape(.rect)
		}
		.buttonStyle(.plain)
		.accessibilityValue(isOpen ? "Expanded" : "Collapsed")
	}
}
