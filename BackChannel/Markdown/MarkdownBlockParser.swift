import Foundation
import Markdown

/// Turns the Markdown of one message into blocks. Runs off the main thread, so that rows have nothing left to parse.
nonisolated struct MarkdownBlockParser {
	/// The folder that relative image paths start from.
	let folder: URL
	private var references = ReferenceScanner()

	init(folder: URL) {
		self.folder = folder
	}

	static func blocks(from text: String, folder: URL) -> [MarkdownBlock] {
		var parser = MarkdownBlockParser(folder: folder)
		// Smart punctuation would turn the "--" of a command into a dash.
		return parser.blocks(in: Document(parsing: text, options: [.disableSmartOpts]))
	}

	private mutating func blocks(in container: any Markup) -> [MarkdownBlock] {
		var contents: [MarkdownBlock.Content] = []
		for child in container.children {
			contents += self.contents(of: child)
		}
		return contents.enumerated().map { MarkdownBlock(id: $0.offset, content: $0.element) }
	}

	private mutating func contents(of markup: any Markup) -> [MarkdownBlock.Content] {
		switch markup {
			case let heading as Heading:
				return [.heading(level: heading.level, inlineText(of: heading))]
			case let paragraph as Paragraph:
				return inlineSegments(of: paragraph).compactMap(\.blockContent)
			case let codeBlock as CodeBlock:
				let code = codeBlock.code.hasSuffix("\n") ? String(codeBlock.code.dropLast()) : codeBlock.code
				if let question = ChatQuestion(language: codeBlock.language, code: code) {
					return [.question(question)]
				}
				return [.code(language: codeBlock.language, code)]
			case let list as UnorderedList:
				return [.list(items(of: Array(list.listItems), firstNumber: nil))]
			case let list as OrderedList:
				return [.list(items(of: Array(list.listItems), firstNumber: Int(clamping: list.startIndex)))]
			case let quote as BlockQuote:
				return [.quote(blocks(in: quote))]
			case let table as Table:
				return [.table(tableContent(of: table))]
			case is ThematicBreak:
				return [.divider]
			case let html as HTMLBlock:
				return [.plainText(ChatFileText.trimmingBlankLines(html.rawHTML))]
			default:
				return blocks(in: markup).map(\.content)
		}
	}

	private mutating func items(of listItems: [ListItem], firstNumber: Int?) -> [MarkdownListItem] {
		var items: [MarkdownListItem] = []
		for (offset, listItem) in listItems.enumerated() {
			let marker: MarkdownListItem.Marker = if let checkbox = listItem.checkbox {
				.checkbox(isChecked: checkbox == .checked)
			} else if let firstNumber {
				.number(firstNumber + offset)
			} else {
				.bullet
			}
			items.append(MarkdownListItem(id: offset, marker: marker, blocks: blocks(in: listItem)))
		}
		return items
	}

	private mutating func tableContent(of table: Table) -> MarkdownTable {
		let header = cells(in: table.head)
		var rows: [[AttributedString]] = []
		for row in table.body.children {
			rows.append(cells(in: row))
		}
		let alignments = table.columnAlignments.map { alignment -> MarkdownTable.Alignment in
			switch alignment {
				case .center: .center
				case .right: .trailing
				default: .leading
			}
		}
		return MarkdownTable(header: header, rows: rows, alignments: alignments)
	}

	private mutating func cells(in row: any Markup) -> [AttributedString] {
		var cells: [AttributedString] = []
		for cell in row.children {
			cells.append(inlineText(of: cell))
		}
		return cells
	}

	// MARK: Text

	nonisolated private enum Segment {
		case text(AttributedString)
		case image(MarkdownImage)

		var blockContent: MarkdownBlock.Content? {
			switch self {
				case .text(let text):
					text.characters.allSatisfy(\.isWhitespace) ? nil : .paragraph(text)
				case .image(let image):
					.image(image)
			}
		}
	}

	nonisolated private struct InlineStyle {
		var intent: InlinePresentationIntent = []
		var link: URL?
		var isInsideLink = false

		func adding(_ addedIntent: InlinePresentationIntent) -> Self {
			var style = self
			style.intent.formUnion(addedIntent)
			return style
		}
	}

	/// The text of a heading or a table cell, where an image is shown as a link to it.
	private mutating func inlineText(of container: any Markup) -> AttributedString {
		var text = AttributedString()
		for segment in inlineSegments(of: container) {
			switch segment {
				case .text(let segmentText):
					text += segmentText
				case .image(let image):
					let name = image.alternativeText.isEmpty ? image.fileURL.lastPathComponent : image.alternativeText
					var linkText = AttributedString(name)
					linkText.link = ChatLink.file(image.fileURL.path(percentEncoded: false)).url
					text += linkText
			}
		}
		return text
	}

	private mutating func inlineSegments(of container: any Markup) -> [Segment] {
		var segments: [Segment] = []
		for child in container.children {
			append(child, style: InlineStyle(), to: &segments)
		}
		return segments
	}

	private mutating func append(_ markup: any Markup, style: InlineStyle, to segments: inout [Segment]) {
		switch markup {
			case let text as Text:
				append(text.string, style: style, to: &segments)
			case let code as InlineCode:
				var codeStyle = style
				codeStyle.intent.insert(.code)
				append(code.code, style: codeStyle, to: &segments)
			case is SoftBreak, is LineBreak:
				// Agents write with single line breaks and mean them.
				append(AttributedString("\n"), to: &segments)
			case let html as InlineHTML:
				append(html.rawHTML, style: style, to: &segments)
			case let image as Image:
				append(image, style: style, to: &segments)
			case let link as Link:
				var linkStyle = style
				linkStyle.link = link.destination.flatMap { ChatLink(destination: $0) }?.url
				linkStyle.isInsideLink = true
				appendChildren(of: link, style: linkStyle, to: &segments)
			case is Emphasis:
				appendChildren(of: markup, style: style.adding(.emphasized), to: &segments)
			case is Strong:
				appendChildren(of: markup, style: style.adding(.stronglyEmphasized), to: &segments)
			case is Strikethrough:
				appendChildren(of: markup, style: style.adding(.strikethrough), to: &segments)
			default:
				appendChildren(of: markup, style: style, to: &segments)
		}
	}

	private mutating func appendChildren(of markup: any Markup, style: InlineStyle, to segments: inout [Segment]) {
		for child in markup.children {
			append(child, style: style, to: &segments)
		}
	}

	private mutating func append(_ string: String, style: InlineStyle, to segments: inout [Segment]) {
		let isCode = style.intent.contains(.code)
		let pieces = style.isInsideLink
			? [ReferenceScanner.Piece(text: string)]
			: references.pieces(in: string, isCode: isCode)
		for piece in pieces {
			var text = AttributedString(piece.text)
			if !style.intent.isEmpty {
				text.inlinePresentationIntent = style.intent
			}
			if let link = piece.link?.url ?? style.link {
				text.link = link
			}
			if isCode {
				InlineCodeAppearance.apply(to: &text)
			}
			append(text, to: &segments)
		}
	}

	private func append(_ text: AttributedString, to segments: inout [Segment]) {
		if case .text(let previousText) = segments.last {
			segments[segments.count - 1] = .text(previousText + text)
		} else {
			segments.append(.text(text))
		}
	}

	private mutating func append(_ image: Image, style: InlineStyle, to segments: inout [Segment]) {
		let alternativeText = image.plainText
		guard let source = image.source, let link = ChatLink(destination: source) else {
			append(alternativeText, style: style, to: &segments)
			return
		}
		switch link {
			case .web(let url):
				// Shown as a link, so that a message can't make the app contact a server.
				var text = AttributedString(alternativeText.isEmpty ? url.absoluteString : alternativeText)
				text.link = url
				append(text, to: &segments)
			case .file, .code:
				segments.append(.image(ImageFile.image(source: source, alternativeText: alternativeText, folder: folder)))
		}
	}
}
