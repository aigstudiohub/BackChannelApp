import Foundation

/// The issue and the project's rules: what the agents work from.
///
/// They're at the top of the file, and nothing there is ever rewritten. A change is a message from the user, which replaces
/// what the top says. That way, agents that have read the top already see the change too.
nonisolated struct ChatBrief: Equatable, Sendable {
	var issue = ""
	var projectRules = ""

	/// What a file says when there's no issue or there are no rules.
	static let missingIssue = "The user hasn’t described the issue yet. Wait for a message that does."
	static let missingRules = "Look for `AGENTS.md` or `CLAUDE.md` at the root of the project, and follow it."

	private static let issueUpdate = "**Updated issue.** This replaces the issue at the top of the file and any earlier update."
	private static let rulesUpdate = "**Updated project rules.** They replace the project’s rules at the top of the file and any earlier update."

	private static let issueHeading = "## Issue"
	private static let messagesHeading = "## Messages"
	private static let rulesLabel = "**Follow the project's rules.**"
	private static let rulesLine = Pattern(#"^\d+\. \*\*Follow the project's rules\.\*\*\s*(.*)$"#)
	private static let numberedLine = Pattern(#"^\d+\. "#)

	// MARK: The top of the file

	init(issue: String = "", projectRules: String = "") {
		self.issue = issue
		self.projectRules = projectRules
	}

	/// Reads the issue and the rules from the text above the first message.
	init(introduction: String) {
		let lines = Self.lines(of: introduction)
		if let range = Self.issueRange(in: lines) {
			let text = ChatFileText.trimmingBlankLines(lines[range].joined(separator: "\n"))
			issue = text == Self.missingIssue ? "" : text
		}
		if let range = Self.rulesRange(in: lines) {
			var ruleLines = Array(lines[range])
			if let firstLine = ruleLines.first, let labelRange = firstLine.range(of: Self.rulesLabel) {
				ruleLines[0] = firstLine[labelRange.upperBound...].trimmingCharacters(in: .whitespaces)
			}
			// The lines after the first are indented, to keep them in their list item.
			let text = ruleLines.map { $0.hasPrefix("\t") ? String($0.dropFirst()) : $0 }.joined(separator: "\n")
			let trimmedText = ChatFileText.trimmingBlankLines(text)
			projectRules = trimmedText == Self.missingRules ? "" : trimmedText
		}
	}

	/// The same text with this issue and these rules in place of the ones in there.
	func replacingBrief(in introduction: String) -> String {
		var lines = Self.lines(of: introduction)
		let issueText = issue.isBlank ? Self.missingIssue : issue
		if let range = Self.issueRange(in: lines) {
			lines.replaceSubrange(range, with: [""] + Self.lines(of: issueText) + [""])
		} else if !issue.isBlank {
			lines += ["", Self.issueHeading, ""] + Self.lines(of: issueText)
		}

		let rulesText = projectRules.isBlank ? Self.missingRules : projectRules
		if let range = Self.rulesRange(in: lines) {
			let number = lines[range.lowerBound].prefix { $0 != "." }
			var ruleLines = Self.lines(of: rulesText)
			for index in ruleLines.indices.dropFirst() where !ruleLines[index].isBlank {
				ruleLines[index] = "\t" + ruleLines[index]
			}
			ruleLines[0] = "\(number). \(Self.rulesLabel) \(ruleLines[0])"
			lines.replaceSubrange(range, with: ruleLines)
		} else if !projectRules.isBlank {
			let position = Self.issueRange(in: lines).map { $0.lowerBound - 1 } ?? lines.count
			lines.insert(contentsOf: ["", "## Project Rules", ""] + Self.lines(of: rulesText) + [""], at: position)
		}
		return lines.joined(separator: "\n")
	}

	/// The text without the issue and its heading, for when the issue is shown on its own.
	static func removingIssue(from introduction: String) -> String {
		var lines = Self.lines(of: introduction)
		if let range = issueRange(in: lines) {
			lines.removeSubrange((range.lowerBound - 1)..<range.upperBound)
		}
		return lines.joined(separator: "\n")
	}

	/// The lines between the Issue heading and the Messages heading. The issue itself can have headings too.
	private static func issueRange(in lines: [String]) -> Range<Int>? {
		guard let headingIndex = lines.firstIndex(where: { isHeading($0, issueHeading) }) else { return nil }
		let start = headingIndex + 1
		let end = lines.lastIndex { isHeading($0, messagesHeading) } ?? lines.count
		return start <= end ? start..<end : start..<lines.count
	}

	/// The rule about the project's rules, up to the next rule.
	private static func rulesRange(in lines: [String]) -> Range<Int>? {
		guard let start = lines.firstIndex(where: { rulesLine.groups(in: $0) != nil }) else { return nil }
		let end = lines[(start + 1)...].firstIndex { numberedLine.groups(in: $0) != nil || $0.hasPrefix("## ") }
		return start..<(end ?? lines.count)
	}

	private static func isHeading(_ line: String, _ heading: String) -> Bool {
		line.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(heading) == .orderedSame
	}

	// MARK: Updates

	/// The message that changes this brief into another one, or `nil` when they're the same.
	func updateMessage(to newBrief: ChatBrief) -> String? {
		let newIssue = Self.contained(newBrief.issue)
		let newRules = Self.contained(newBrief.projectRules)
		var parts: [String] = []
		if newIssue != Self.contained(issue) {
			parts += [Self.issueUpdate, newIssue.isEmpty ? Self.missingIssue : newIssue]
		}
		if newRules != Self.contained(projectRules) {
			parts += [Self.rulesUpdate, newRules.isEmpty ? Self.missingRules : newRules]
		}
		return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
	}

	/// What an update message changed.
	nonisolated struct Changes: Equatable, Sendable {
		var includesIssue = false
		var includesRules = false
	}

	/// Takes over what an update message says. Any other message changes nothing.
	mutating func apply(messageBody: String) -> Changes {
		var changes = Changes()
		guard messageBody.hasPrefix(Self.issueUpdate) || messageBody.hasPrefix(Self.rulesUpdate) else { return changes }
		let lines = Self.lines(of: messageBody)
		let rulesIndex = lines.firstIndex(of: Self.rulesUpdate)
		if lines.first == Self.issueUpdate {
			let text = ChatFileText.trimmingBlankLines(lines[1..<(rulesIndex ?? lines.count)].joined(separator: "\n"))
			issue = text == Self.missingIssue ? "" : text
			changes.includesIssue = true
		}
		if let rulesIndex {
			let text = ChatFileText.trimmingBlankLines(lines[(rulesIndex + 1)...].joined(separator: "\n"))
			projectRules = text == Self.missingRules ? "" : text
			changes.includesRules = true
		}
		return changes
	}

	/// The text as it's safe to have in a message, without a line that would look like the start of an update.
	private static func contained(_ text: String) -> String {
		lines(of: MessageComposer.containing(text))
			.map { $0 == issueUpdate || $0 == rulesUpdate ? " \($0)" : $0 }
			.joined(separator: "\n")
	}

	private static func lines(of text: String) -> [String] {
		text.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
	}
}
