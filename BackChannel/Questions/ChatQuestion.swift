import Foundation

/// A question for the user that an agent wrote in a `question` code block: the question first, then one option per line.
nonisolated struct ChatQuestion: Hashable, Sendable {
	let text: String
	let options: [String]
	/// Whether you can choose more than one option.
	let allowsSeveral: Bool

	private static let optionLine = Pattern(#"^\s*(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?(.*\S)\s*$"#)

	/// Returns `nil` for a code block that isn't a question.
	init?(language: String?, code: String) {
		let words = (language ?? "").lowercased().split(whereSeparator: \.isWhitespace)
		guard words.first == "question" else { return nil }

		var textLines: [String] = []
		var options: [String] = []
		for line in code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
			if let match = Self.optionLine.matches(in: line).first, let range = Range(match.range(at: 1), in: line) {
				options.append(String(line[range]))
			} else if options.isEmpty {
				textLines.append(line.trimmingCharacters(in: .whitespaces))
			} else if !line.isBlank {
				// The rest of an option that was wrapped.
				options[options.count - 1] += " " + line.trimmingCharacters(in: .whitespaces)
			}
		}
		text = ChatFileText.trimmingBlankLines(textLines.joined(separator: "\n"))
		guard !text.isEmpty else { return nil }

		// The same option twice couldn't be told apart.
		var seenOptions: Set<String> = []
		self.options = options.filter { seenOptions.insert($0).inserted }
		allowsSeveral = words.dropFirst().contains("multiple")
	}

	var plainText: String {
		var lines = [text]
		for option in options {
			lines.append("• \(option)")
		}
		return lines.joined(separator: "\n")
	}

	/// The question as a Markdown quote, which is how an answer starts.
	private var quote: String {
		text.split(separator: "\n", omittingEmptySubsequences: false)
			.map { $0.isEmpty ? ">" : "> \($0)" }
			.joined(separator: "\n")
	}

	/// - Parameter reference: Who asked, and when. The quote starts with it.
	func answerText(to reference: AnswerReference, choosing chosenOptions: [String], comment: String) -> String {
		var parts = ["\(reference.line)\n>\n\(quote)"]
		if !chosenOptions.isEmpty {
			parts.append(chosenOptions.map { Self.answerLine(for: $0) }.joined(separator: "\n"))
		}
		let comment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
		if !comment.isEmpty {
			parts.append(comment)
		}
		return parts.joined(separator: "\n\n")
	}

	/// What a message answers to this question, or `nil` when the message isn't about it.
	func answer(in messageBody: String) -> String? {
		let quoteAndAnswer = AnswerReference.separated(from: messageBody).body
		guard quoteAndAnswer.hasPrefix(quote + "\n\n") else { return nil }
		let answer = ChatFileText.trimmingBlankLines(String(quoteAndAnswer.dropFirst(quote.count)))
		return answer.isEmpty ? nil : answer
	}

	func isChosen(_ option: String, in answer: String) -> Bool {
		let optionLine = Self.answerLine(for: option)
		return Self.lines(of: answer).contains(optionLine)
	}

	/// The part of an answer that isn't one of the options.
	func comment(in answer: String) -> String {
		let optionLines = Set(options.map { Self.answerLine(for: $0) })
		let commentLines = Self.lines(of: answer).drop { optionLines.contains($0) }
		return ChatFileText.trimmingBlankLines(commentLines.joined(separator: "\n"))
	}

	private static func answerLine(for option: String) -> String {
		"- \(option)"
	}

	private static func lines(of text: String) -> [String] {
		text.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
	}
}
