import AppKit
import SwiftUI

/// Draws the blocks of a message, a list item or a quote.
struct MarkdownBlocksView: View {
	let blocks: [MarkdownBlock]
	var spacing: CGFloat = 10

	var body: some View {
		VStack(alignment: .leading, spacing: spacing) {
			ForEach(blocks) { block in
				MarkdownBlockView(content: block.content)
			}
		}
	}
}

private struct MarkdownBlockView: View {
	let content: MarkdownBlock.Content

	var body: some View {
		switch content {
			case .heading(let level, let text):
				MessageText(text: text)
					.font(Self.headingFont(level: level))
					.padding(.top, 4)
					.accessibilityAddTraits(.isHeader)
			case .paragraph(let text):
				MessageText(text: text)
			case .code(let language, let code):
				CodeBlockView(language: language, code: code)
			case .question(let question):
				QuestionCard(question: question)
			case .list(let items):
				MarkdownListView(items: items)
			case .quote(let blocks):
				MarkdownBlocksView(blocks: blocks)
					.foregroundStyle(.secondary)
					.padding(.leading, 14)
					.overlay(alignment: .leading) {
						Capsule()
							.fill(.quaternary)
							.frame(width: 3)
					}
			case .table(let table):
				MarkdownTableView(table: table)
			case .image(let image):
				MarkdownImageView(image: image)
			case .plainText(let text):
				Text(verbatim: text)
					.font(.callout.monospaced())
					.foregroundStyle(.secondary)
					.textSelection(.enabled)
			case .divider:
				Divider()
		}
	}

	private static func headingFont(level: Int) -> Font {
		switch level {
			case 1: .title2.weight(.semibold)
			case 2: .title3.weight(.semibold)
			default: .headline
		}
	}
}

private struct MarkdownListView: View {
	let items: [MarkdownListItem]

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			ForEach(items) { item in
				HStack(alignment: .firstTextBaseline, spacing: 7) {
					MarkerView(marker: item.marker)
						.frame(minWidth: 16, alignment: .trailing)
					MarkdownBlocksView(blocks: item.blocks, spacing: 6)
				}
			}
		}
	}

	private struct MarkerView: View {
		let marker: MarkdownListItem.Marker

		var body: some View {
			switch marker {
				case .bullet:
					Text(verbatim: "•")
						.foregroundStyle(.secondary)
				case .number(let number):
					Text(verbatim: "\(number).")
						.monospacedDigit()
						.foregroundStyle(.secondary)
				case .checkbox(let isChecked):
					Image(systemName: isChecked ? "checkmark.square.fill" : "square")
						.foregroundStyle(.secondary)
						.accessibilityLabel(isChecked ? "Done" : "Not done")
			}
		}
	}
}

private struct CodeBlockView: View {
	let language: String?
	let code: String
	@State private var wasCopied = false
	@Environment(\.findHighlight) private var findHighlight

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			HStack {
				Text(verbatim: language ?? "")
					.font(.caption)
					.foregroundStyle(.secondary)
				Spacer()
				Button(wasCopied ? "Copied" : "Copy", action: copy)
					.buttonStyle(.borderless)
					.font(.caption)
			}
			.padding(.horizontal, 12)
			.padding(.vertical, 6)

			Divider()

			ScrollView(.horizontal) {
				Text(AttributedString(code).marking(findHighlight))
					.font(.callout.monospaced())
					.textSelection(.enabled)
					.fixedSize()
					.padding(12)
			}
			.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
		}
		.background(.primary.opacity(0.05), in: .rect(cornerRadius: 10))
		.overlay {
			RoundedRectangle(cornerRadius: 10).strokeBorder(.separator)
		}
		.task(id: wasCopied) {
			guard wasCopied else { return }
			try? await Task.sleep(for: .seconds(1.5))
			wasCopied = false
		}
	}

	private func copy() {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(code, forType: .string)
		wasCopied = true
	}
}

private struct MarkdownTableView: View {
	let table: MarkdownTable

	private static let maximumCellWidth: CGFloat = 340

	var body: some View {
		ScrollView(.horizontal) {
			Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
				row(table.header)
					.fontWeight(.semibold)
				ForEach(table.rows.indices, id: \.self) { rowIndex in
					Divider()
						.gridCellUnsizedAxes(.horizontal)
					row(table.rows[rowIndex])
				}
			}
			.overlay {
				RoundedRectangle(cornerRadius: 8).strokeBorder(.separator)
			}
			.padding(1)
		}
		.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
	}

	@ViewBuilder
	private func row(_ cells: [AttributedString]) -> some View {
		GridRow {
			ForEach(cells.indices, id: \.self) { column in
				CappedWidthLayout(maximumWidth: Self.maximumCellWidth) {
					MessageText(text: cells[column])
				}
				.padding(.horizontal, 12)
				.padding(.vertical, 7)
				.gridColumnAlignment(alignment(of: column))
			}
		}
	}

	private func alignment(of column: Int) -> HorizontalAlignment {
		guard table.alignments.indices.contains(column) else { return .leading }
		return switch table.alignments[column] {
			case .leading: .leading
			case .center: .center
			case .trailing: .trailing
		}
	}
}

/// Lets text be as wide as it wants, up to a limit where it starts to wrap. A frame can't do that inside a scroll view,
/// where there's no width to start from.
nonisolated private struct CappedWidthLayout: Layout {
	let maximumWidth: CGFloat

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
		guard let content = subviews.first else { return .zero }
		let width = min(content.sizeThatFits(.unspecified).width, maximumWidth, max(proposal.width ?? .infinity, 40))
		return content.sizeThatFits(ProposedViewSize(width: width, height: nil))
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
		subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
	}
}
