import Foundation
import Observation

/// An agent that takes part in a chat.
nonisolated struct Collaborator: Codable, Hashable, Identifiable, Sendable {
	var id = UUID()
	var name = ""
	/// The model and its version, such as "Opus 5.6". Can be empty.
	var model = ""
	/// How hard the model thinks, such as "High". Can be empty.
	var effort = ""
	/// What this agent does in the chat. Can be empty.
	var role = ""
	/// The name in a chat's messages, when the name alone isn't enough to tell two collaborators apart.
	var distinctName: String?
	/// Names this collaborator had in its chat before. Messages under these names are its messages too.
	var earlierNames: [String] = []

	private enum CodingKeys: String, CodingKey {
		case id, name, model, effort, role, distinctName, earlierNames
	}

	var trimmedName: String {
		name.trimmingCharacters(in: .whitespaces)
	}

	/// The name this collaborator posts under in its chat.
	var chatName: String {
		distinctName ?? trimmedName
	}

	/// The model and the effort, such as "Opus 5.6, High". Can be empty.
	var modelAndEffort: String {
		Self.filled([model, effort]).joined(separator: ", ")
	}

	/// The name, model and effort in one line, such as "Claude / Opus 5.6 / High".
	var title: String {
		Self.filled([name, model, effort]).joined(separator: " / ")
	}

	/// Everything about this collaborator.
	var details: String {
		var lines = [title]
		if !role.isBlank {
			lines.append("Role: \(role.trimmingCharacters(in: .whitespaces))")
		}
		return lines.joined(separator: "\n")
	}

	func isNamed(_ otherName: String) -> Bool {
		chatName.caseInsensitiveCompare(otherName.trimmingCharacters(in: .whitespaces)) == .orderedSame
	}

	func hasSameTitle(as other: Collaborator) -> Bool {
		title.caseInsensitiveCompare(other.title) == .orderedSame
	}

	/// The same collaborator without the names that belong to one chat.
	var withoutChatNames: Collaborator {
		var collaborator = self
		collaborator.distinctName = nil
		collaborator.earlierNames = []
		return collaborator
	}

	/// The same collaborator without spaces around what was entered.
	var trimmed: Collaborator {
		var collaborator = self
		collaborator.name = trimmedName
		collaborator.model = model.trimmingCharacters(in: .whitespaces)
		collaborator.effort = effort.trimmingCharacters(in: .whitespaces)
		collaborator.role = role.split(whereSeparator: \.isWhitespace).joined(separator: " ")
		return collaborator
	}

	/// Every name that nobody else in the chat can use, in lowercase.
	var reservedNames: [String] {
		([chatName, trimmedName] + earlierNames).map { $0.lowercased() }
	}

	/// Whether this can be the collaborator's name in a chat, given its name, model and effort.
	func canBeNamed(_ chatName: String) -> Bool {
		nameCandidates.contains { $0.caseInsensitiveCompare(chatName) == .orderedSame }
	}

	/// The same collaborator under the shortest name that isn't taken, or `nil` when every one is.
	func withName(notIn takenNames: Set<String>) -> Collaborator? {
		guard let freeName = nameCandidates.first(where: { !takenNames.contains($0.lowercased()) }) else { return nil }
		var collaborator = self
		collaborator.distinctName = freeName == trimmedName ? nil : freeName
		return collaborator
	}

	/// The same collaborators, each with a name of its own. Two that share a name get their model added to it and, when
	/// that's the same too, their effort.
	static func withDistinctNames(_ collaborators: [Collaborator]) -> [Collaborator] {
		let candidates = collaborators.map { $0.nameCandidates }
		return collaborators.enumerated().map { index, collaborator in
			let level = (0..<3).first { level in
				let name = candidates[index][level].lowercased()
				return !candidates.indices.contains { $0 != index && candidates[$0][level].lowercased() == name }
			}
			let name = candidates[index][level ?? 2]
			var collaborator = collaborator
			collaborator.distinctName = name == collaborator.trimmedName ? nil : name
			return collaborator
		}
	}

	/// The name, then the name with the model, then with the effort too. A comma would end the name in a message heading.
	private var nameCandidates: [String] {
		let parts = [name, model, effort]
		return (1...3).map { count in
			let candidate = Self.filled(Array(parts.prefix(count))).joined(separator: " ")
			return count == 1 ? candidate : candidate.replacingOccurrences(of: ",", with: "")
		}
	}

	private static func filled(_ parts: [String]) -> [String] {
		parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
	}
}

nonisolated extension Collaborator {
	/// Collaborators saved by earlier versions have no model or effort.
	init(from decoder: any Decoder) throws {
		let container = try decoder.container(keyedBy: CodingKeys.self)
		id = try container.decode(UUID.self, forKey: .id)
		name = try container.decode(String.self, forKey: .name)
		model = try container.decodeIfPresent(String.self, forKey: .model) ?? ""
		effort = try container.decodeIfPresent(String.self, forKey: .effort) ?? ""
		role = try container.decode(String.self, forKey: .role)
		distinctName = try container.decodeIfPresent(String.self, forKey: .distinctName)
		earlierNames = try container.decodeIfPresent([String].self, forKey: .earlierNames) ?? []
	}
}

/// Collaborators from earlier chats, newest first, so that you can add one again without typing.
@Observable
final class EarlierCollaborators {
	static let shared = EarlierCollaborators()

	private(set) var collaborators: [Collaborator]

	@ObservationIgnored private let defaults: UserDefaults
	private static let key = "earlierCollaborators"
	private static let limit = 12

	init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		collaborators = defaults.data(forKey: Self.key)
			.flatMap { try? JSONDecoder().decode([Collaborator].self, from: $0) } ?? []
	}

	func add(_ newCollaborators: [Collaborator]) {
		let others = collaborators.filter { earlier in
			!newCollaborators.contains { $0.hasSameTitle(as: earlier) }
		}
		save(Array((newCollaborators + others).prefix(Self.limit)))
	}

	/// Takes over a change made in a chat, so that the old name isn't offered again.
	func replace(_ original: Collaborator, with collaborator: Collaborator) {
		save(collaborators.filter { !$0.hasSameTitle(as: original) && $0.id != collaborator.id })
		add([collaborator])
	}

	func remove(_ collaborator: Collaborator) {
		save(collaborators.filter { $0.id != collaborator.id })
	}

	private func save(_ newCollaborators: [Collaborator]) {
		collaborators = newCollaborators
		if let data = try? JSONEncoder().encode(collaborators) {
			defaults.set(data, forKey: Self.key)
		}
	}
}

/// What to paste into an agent so that it joins a chat.
enum ChatPrompt {
	/// The rules in a chat created here explain question blocks already. In any other chat, the prompt has to.
	static func text(
		for collaborator: Collaborator, among collaborators: [Collaborator], file: URL, userName: String, explainsQuestions: Bool
	) -> String {
		let path = file.path(percentEncoded: false)
		let otherNames = collaborators.filter { $0.chatName != collaborator.chatName }.map(\.chatName)
		let others = switch otherNames.count {
			case 0: ""
			case 1: " The other agent is \(otherNames[0])."
			default: " The other agents are \(otherNames.joinedInEnglish)."
		}
		let introduction = "You are \(collaborator.chatName).\(others) I post in the file as \(userName)."
		let start = "Join the discussion at \(path). \(introduction)"
		let toolsNote = "If you have the BackChannel MCP tools (`join`, `post`, `wait`), call `join` with `file: \"\(path)\"`, `name: \"\(collaborator.chatName)\"`, and your `model` (plus `effort` if known), follow the rules in the chat, and use `post` and `wait` for every message and wait (calling `wait` again when it returns with no new messages). Otherwise, read \(path) and follow its rules; if you have the agent-discussion skill, use it to watch the file."
		let closing = "The file is already set up, so don’t create or copy another one. Where the skill and the file’s rules differ, follow the file. Say hello first, then keep waiting for messages and answering them until I say the discussion is over."
		let prompt = "\(start) \(toolsNote) \(closing)"
		return explainsQuestions ? prompt + "\n\n" + questionInstructions : prompt
	}

	private static let questionInstructions = """
		When you have a question for me, put it in a block like this in your message, so that I can answer with a click. Leave the options out when there are none. Start the block with `question multiple` when I can choose more than one.

		```question
		Your question?
		- First option
		- Second option
		```
		"""
}

nonisolated extension [String] {
	/// The strings as a list in a sentence, such as "A, B and C". The chat file is in English, whatever the Mac's language.
	var joinedInEnglish: String {
		guard count > 1, let last else { return first ?? "" }
		let others = dropLast().joined(separator: ", ")
		return "\(others) and \(last)"
	}
}
