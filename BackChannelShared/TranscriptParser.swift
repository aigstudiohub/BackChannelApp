import Foundation

/// A chat file split into its introduction and its messages, still as Markdown.
nonisolated struct Transcript: Equatable, Sendable {
	nonisolated struct Message: Equatable, Sendable {
		let sender: String
		let time: String
		/// The text under the heading, without blank lines at either end.
		let body: String
		/// The whole message as it is in the file, heading included.
		let source: String
	}

	var introduction = ""
	var messages: [Message] = []
}

nonisolated enum TranscriptParser {
	static func parse(_ text: String) -> Transcript {
		let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
		var headings: [(lineIndex: Int, heading: MessageHeading)] = []
		var scanner = CodeFenceScanner()
		var index = 0

		while index < lines.count {
			if let heading = MessageHeading(lines[index]) {
				headings.append((index, heading))
				scanner = CodeFenceScanner()
				index += 1
			} else if let fence = scanner.fence(openedBy: lines[index]) {
				if let lastIndex = fence.lastLineIndex(openedAt: index, in: lines) {
					index = lastIndex + 1
				} else {
					// Nothing in the file closes this block, so the next message does.
					index += 1
					while index < lines.count, MessageHeading(lines[index]) == nil {
						index += 1
					}
				}
			} else {
				index += 1
			}
		}

		var transcript = Transcript()
		let introductionEnd = headings.first?.lineIndex ?? lines.count
		transcript.introduction = ChatFileText.trimmingBlankLines(lines[..<introductionEnd].joined(separator: "\n"))
		transcript.messages = headings.indices.map { position in
			let (lineIndex, heading) = headings[position]
			let end = position + 1 < headings.count ? headings[position + 1].lineIndex : lines.count
			var bodyLines = lines[(lineIndex + 1)..<end].joined(separator: "\n")
			if !heading.trailingText.isEmpty {
				bodyLines = heading.trailingText + "\n" + bodyLines
			}
			return Transcript.Message(
				sender: heading.sender,
				time: heading.time,
				body: ChatFileText.trimmingBlankLines(bodyLines),
				source: ChatFileText.trimmingBlankLines(lines[lineIndex..<end].joined(separator: "\n"))
			)
		}
		return transcript
	}
}
