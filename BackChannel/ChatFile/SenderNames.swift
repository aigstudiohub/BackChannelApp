import Foundation

/// The names to show for collaborators that posted under other names before.
///
/// The headings in the file keep the names they were written with. Only what the app shows and copies changes.
nonisolated struct SenderNames: Equatable, Sendable {
	/// The current names, by earlier name in lowercase.
	private var currentNames: [String: String] = [:]

	/// - Parameter userNames: Every name the user posts under, in lowercase. Those messages are never renamed.
	init(of collaborators: [Collaborator], userNames: Set<String>) {
		for collaborator in collaborators {
			for earlierName in collaborator.earlierNames where !userNames.contains(earlierName.lowercased()) {
				currentNames[earlierName.lowercased()] = collaborator.chatName
			}
		}
	}

	var isEmpty: Bool {
		currentNames.isEmpty
	}

	/// The name to show for a sender in the file.
	func name(for sender: String) -> String {
		currentNames[sender.lowercased()] ?? sender
	}

	/// A message as Markdown, with this name in its heading.
	func source(_ source: String, renamedTo name: String) -> String {
		guard source.hasPrefix("### "), let comma = source.firstIndex(of: ",") else { return source }
		return "### \(name)\(source[comma...])"
	}

	/// The text of a whole chat file with the current names in its headings.
	func renamingHeadings(in text: String) -> String {
		let transcript = TranscriptParser.parse(text)
		var parts = transcript.introduction.isEmpty ? [] : [transcript.introduction]
		for message in transcript.messages {
			let newName = name(for: message.sender)
			parts.append(newName == message.sender ? message.source : source(message.source, renamedTo: newName))
		}
		return parts.joined(separator: "\n\n") + "\n"
	}
}
