import Foundation

/// The text of a message without its Markdown, for Copy Message.
nonisolated extension [MarkdownBlock] {
	var plainText: String {
		map(\.plainText).joined(separator: "\n\n")
	}
}

nonisolated extension MarkdownBlock {
	var plainText: String {
		switch content {
			case .heading(_, let text), .paragraph(let text):
				String(text.characters)
			case .code(_, let text), .plainText(let text):
				text
			case .question(let question):
				question.plainText
			case .list(let items):
				items.map(\.plainText).joined(separator: "\n")
			case .quote(let blocks):
				blocks.plainText
			case .table(let table):
				([table.header] + table.rows)
					.map { row in row.map { String($0.characters) }.joined(separator: "\t") }
					.joined(separator: "\n")
			case .image(let image):
				image.fileURL.path(percentEncoded: false)
			case .divider:
				"———"
		}
	}
}

nonisolated extension MarkdownListItem {
	var plainText: String {
		let prefix = switch marker {
			case .bullet: "• "
			case .number(let number): "\(number). "
			case .checkbox(let isChecked): isChecked ? "☑ " : "☐ "
		}
		let indentation = String(repeating: " ", count: prefix.count)
		return prefix + blocks.map(\.plainText).joined(separator: "\n")
			.replacingOccurrences(of: "\n", with: "\n" + indentation)
	}
}
