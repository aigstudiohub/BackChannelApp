import Foundation

/// One piece of a message, ready to draw.
nonisolated struct MarkdownBlock: Identifiable, Equatable, Sendable {
	nonisolated enum Content: Equatable, Sendable {
		case heading(level: Int, AttributedString)
		case paragraph(AttributedString)
		case code(language: String?, String)
		case question(ChatQuestion)
		case list([MarkdownListItem])
		case quote([MarkdownBlock])
		case table(MarkdownTable)
		case image(MarkdownImage)
		case plainText(String)
		case divider
	}

	let id: Int
	let content: Content

	/// The text of this block in one line, for previews.
	var previewText: String? {
		switch content {
			case .heading(_, let text), .paragraph(let text):
				Self.singleLine(String(text.characters))
			case .code(_, let text), .plainText(let text):
				Self.singleLine(text)
			case .question(let question):
				Self.singleLine(question.text)
			case .list(let items):
				items.lazy.compactMap { $0.blocks.previewText }.first
			case .quote(let blocks):
				blocks.previewText
			case .table(let table):
				Self.singleLine(table.header.map { String($0.characters) }.joined(separator: ", "))
			case .image(let image):
				image.alternativeText.isEmpty ? "Image" : image.alternativeText
			case .divider:
				nil
		}
	}

	var containsMissingImage: Bool {
		switch content {
			case .image(let image):
				image.pointSize == nil
			case .list(let items):
				items.contains { $0.blocks.contains(where: \.containsMissingImage) }
			case .quote(let blocks):
				blocks.contains(where: \.containsMissingImage)
			default:
				false
		}
	}

	private static func singleLine(_ text: String) -> String? {
		let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
		return line.isEmpty ? nil : line
	}
}

nonisolated extension [MarkdownBlock] {
	var previewText: String? {
		lazy.compactMap(\.previewText).first
	}
}

nonisolated struct MarkdownListItem: Identifiable, Equatable, Sendable {
	nonisolated enum Marker: Equatable, Sendable {
		case bullet
		case number(Int)
		case checkbox(isChecked: Bool)
	}

	let id: Int
	let marker: Marker
	let blocks: [MarkdownBlock]
}

nonisolated struct MarkdownTable: Equatable, Sendable {
	nonisolated enum Alignment: Equatable, Sendable {
		case leading
		case center
		case trailing
	}

	let header: [AttributedString]
	let rows: [[AttributedString]]
	let alignments: [Alignment]
}

nonisolated struct MarkdownImage: Hashable, Sendable {
	let fileURL: URL
	let alternativeText: String
	/// The size to draw the image at, or `nil` when the file can't be read.
	let pointSize: CGSize?
}
