import Darwin
import Foundation

/// The text that a new chat starts from, with a `{{NAME}}` for everything that differs between chats.
nonisolated struct ChatTemplate: Sendable {
	nonisolated enum Field: String, Sendable {
		case title = "TITLE"
		case file = "FILE"
		case participants = "PARTICIPANTS"
		case collaborators = "COLLABORATORS"
		case exampleName = "EXAMPLE_NAME"
		case exampleHeadings = "EXAMPLE_HEADINGS"
		case user = "USER"
		case changes = "CHANGES"
		case projectRules = "PROJECT_RULES"
		case issue = "ISSUE"
	}

	static let discussion = ChatTemplate(text: """
		# {{TITLE}}

		{{PARTICIPANTS}} and the user work through one issue here. The user posts as {{USER}} and can post at any time. The user's messages come first.

		## Collaborators

		{{COLLABORATORS}}

		## Rules

		1. **Add messages at the end only.** Never edit or delete an earlier message, and never rewrite the whole file. If you have the BackChannel MCP tools, call `join` once and use `post` for every message (it handles locking and checks for missed messages). Otherwise append from the terminal, so that two messages posted at once can't overwrite each other. Use your own name:

			```bash
			cat >> {{FILE}} <<'EOF'

			### {{EXAMPLE_NAME}}, 14:32

			Your message.
			EOF
			```

		2. **Start every message with a heading** that has your name and the time: {{EXAMPLE_HEADINGS}}. Use bold text for any headings inside a message.
		3. **Say hello first.** Make sure everyone can hear each other before starting on the issue.
		4. **Diagnose separately.** Work out your own diagnosis from the code before you read anyone else's. When using the BackChannel tools, pass `headers_only: true` to `wait` and `post` until your own diagnosis is finished.
		5. **Back every claim with code.** Give the file and line, and open the lines that others cite. Say so when something is a guess, and what would prove it wrong.
		6. **Think critically.** Check that a diagnosis explains everything the user sees. If something doesn't make sense, say so, whoever wrote it. Don't agree just to finish, and don't repeat a point that has been answered.
		7. **Trace a fix through every case** before you agree to it.
		8. **Don't change any code while discussing.** Once you agree, post one plan and wait for the user to approve it. {{CHANGES}}
		9. **Follow the project's rules.** {{PROJECT_RULES}}
		10. **Pause and ask the user** when you all agree, when you're stuck, or after 10 messages each. Keep waiting for messages meanwhile. Only the user ends the discussion.
		11. **Put a question for the user in a question block.** The user can then answer it with a click. Write the question first, then one option per line. Leave the options out when there are none to choose from. Start the block with `question multiple` when the user can choose more than one. The answer is a message from {{USER}} that names who asked and when, and quotes the question.

			```question
			Which fix should we use?
			- The smaller fix
			- The complete fix
			```

		## Waiting for a reply

		If you have the BackChannel MCP tools, call `wait` after posting. When it returns with no new messages, call `wait` again. Stop only when the user says the discussion is over.

		Otherwise, keep your turn open until the user says the discussion is over. After posting, read anything new in the file, then run this with `n` set to the last line number you've read. The command waits for a new message and prints it. If it's cut off, run it again.

		```bash
		n=0; until [ "$(wc -l < {{FILE}})" -gt "$n" ]; do sleep 2; done; sleep 1; tail -n "+$((n + 1))" {{FILE}}
		```

		## Issue

		{{ISSUE}}

		## Messages

		""")

	private static let placeholder = Pattern(#"\{\{([A-Z][A-Z0-9_]*)\}\}"#)
	private static let listItem = Pattern(#"^\s*(?:\d+[.)]|[-*+])\s"#)

	let text: String

	/// Fills in every field in one pass, so that a `{{…}}` inside a value stays as you wrote it.
	func filled(with values: [Field: String]) -> String {
		text.split(separator: "\n", omittingEmptySubsequences: false)
			.map { fill(String($0), with: values) }
			.joined(separator: "\n")
	}

	private func fill(_ line: String, with values: [Field: String]) -> String {
		let isListItem = Self.listItem.groups(in: line) != nil
		var result = ""
		var position = line.startIndex
		for match in Self.placeholder.matches(in: line) {
			guard let range = Range(match.range, in: line), let nameRange = Range(match.range(at: 1), in: line) else { continue }
			result += line[position..<range.lowerBound]
			position = range.upperBound
			if let field = Field(rawValue: String(line[nameRange])), let value = values[field] {
				// A value can't start a message or leave a code block open, just like a message you type.
				let safeValue = MessageComposer.containing(value)
				result += isListItem ? Self.indentingContinuationLines(of: safeValue) : safeValue
			} else {
				result += line[range]
			}
		}
		return result + line[position...]
	}

	/// Keeps a value with several lines inside its list item.
	private static func indentingContinuationLines(of value: String) -> String {
		value.split(separator: "\n", omittingEmptySubsequences: false)
			.enumerated()
			.map { index, line in index == 0 || line.isBlank ? String(line) : "\t\(line)" }
			.joined(separator: "\n")
	}
}

nonisolated enum ChatFileCreator {
	nonisolated enum Failure: LocalizedError {
		case alreadyExists(String)
		case cannotCreate(Int32)

		var errorDescription: String? {
			switch self {
				case .alreadyExists(let name):
					"A file named “\(name)” already exists. Enter another name."
				case .cannotCreate(let code):
					"The chat wasn’t created. \(String(cString: strerror(code)))."
			}
		}
	}

	/// Creates the file, and fails when there already is one. The check and the creation are a single step.
	static func create(_ text: String, at url: URL) throws {
		let path = url.path(percentEncoded: false)
		let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
		guard descriptor >= 0 else {
			throw errno == EEXIST ? Failure.alreadyExists(url.lastPathComponent) : Failure.cannotCreate(errno)
		}
		defer { close(descriptor) }

		let bytes = Array(text.utf8)
		var writtenCount = 0
		while writtenCount < bytes.count {
			let count = bytes[writtenCount...].withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
			if count < 0, errno == EINTR { continue }
			guard count > 0 else {
				let code = errno
				// This file didn't exist a moment ago, so only the part written here is removed.
				unlink(path)
				throw Failure.cannotCreate(code)
			}
			writtenCount += count
		}
	}
}
