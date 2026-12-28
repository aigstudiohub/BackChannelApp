import Foundation

/// The line above the question in an answer: `> **Gemini asked at 17:02:**`. It tells the agents whose question it was.
nonisolated struct AnswerReference: Hashable, Sendable {
	/// The name that the agent had when you answered.
	let asker: String
	/// When the question was asked, as written in the chat file.
	let time: String

	private static let pattern = Pattern(#"^> \*\*(.+) asked at (\d{1,2}:\d{2}):\*\*$"#)

	var line: String {
		"> **\(asker) asked at \(time):**"
	}

	/// Takes the line off the start of a message. Answers from before the line was added don't have one.
	static func separated(from messageBody: String) -> (reference: AnswerReference?, body: String) {
		guard messageBody.hasPrefix("> **") else { return (nil, messageBody) }
		let lines = messageBody.split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false)
		guard lines.count == 3, lines[1] == ">" else { return (nil, messageBody) }
		guard let groups = pattern.groups(in: String(lines[0])), let asker = groups[1], let time = groups[2] else {
			return (nil, messageBody)
		}
		return (AnswerReference(asker: asker, time: time), String(lines[2]))
	}
}

/// The question that a message of yours answers.
nonisolated struct AnsweredQuestion: Equatable, Sendable {
	/// The asker's current name.
	let asker: String
	let time: String
	/// The message with the question, or `nil` when it's no longer in the file.
	let messageID: ChatMessage.ID?
	/// Whether the message itself says who asked. When it doesn't, the question was found by its text.
	let isNamedInMessage: Bool

	/// Finds the question. When several messages ask the same thing, it's the one that the answer names, or else the latest.
	///
	/// - Parameter earlierMessages: The agents' messages above the answer.
	init?(answer: ChatMessage, earlierMessages: [ChatMessage], senderNames: SenderNames) {
		let reference = AnswerReference.separated(from: answer.body).reference
		let candidates = earlierMessages.filter { message in
			message.blocks.questions.contains { $0.answer(in: answer.body) != nil }
		}
		var questionMessage = candidates.last
		if let reference {
			let askerName = senderNames.name(for: reference.asker).lowercased()
			let namedMessage = candidates.last { $0.time == reference.time && $0.sender.lowercased() == askerName }
			questionMessage = namedMessage ?? questionMessage
		}

		if let questionMessage {
			asker = questionMessage.sender
			time = questionMessage.time
			messageID = questionMessage.id
		} else if let reference {
			asker = senderNames.name(for: reference.asker)
			time = reference.time
			messageID = nil
		} else {
			return nil
		}
		isNamedInMessage = reference != nil
	}
}

nonisolated extension [MarkdownBlock] {
	/// Every question in a message, including ones inside a list or a quote.
	var questions: [ChatQuestion] {
		flatMap { block -> [ChatQuestion] in
			switch block.content {
				case .question(let question): [question]
				case .list(let items): items.flatMap(\.blocks.questions)
				case .quote(let blocks): blocks.questions
				default: []
			}
		}
	}

	/// An answer without the line that says who asked, for where that's shown separately.
	var withoutAnswerReference: [MarkdownBlock] {
		guard let firstBlock = first, case .quote(let quotedBlocks) = firstBlock.content else { return self }
		let question = MarkdownBlock(id: firstBlock.id, content: .quote(Array(quotedBlocks.dropFirst())))
		return [question] + dropFirst()
	}
}

nonisolated extension ChatMessage {
	/// The start of the message in one line. A reply that starts with a quote shows what comes after it.
	var previewText: String? {
		if let firstBlock = blocks.first, case .quote = firstBlock.content {
			let reply = Array(blocks.dropFirst())
			return reply.previewText ?? blocks.previewText
		}
		return blocks.previewText
	}
}
