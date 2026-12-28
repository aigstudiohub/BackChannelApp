import Foundation

/// List of open Backchannel chats and their participants, maintained by the app for the MCP helper.
nonisolated struct ChatRegistry: Codable, Equatable, Sendable {
	nonisolated struct CollaboratorEntry: Codable, Equatable, Sendable {
		var name: String
		var earlierNames: [String]
	}

	nonisolated struct ChatEntry: Codable, Equatable, Sendable {
		var path: String
		var userName: String
		var collaborators: [CollaboratorEntry]
		var removedCollaborators: [CollaboratorEntry]
	}

	nonisolated enum ResolvedIdentity: Equatable, Sendable {
		case collaborator(currentName: String, allNames: Set<String>)
		case adHoc(name: String)
		case removed(currentName: String)
		case forbiddenUserName
		case unknownCollaborator(allowed: [String])
		case invalidName(String)
	}

	var version: Int = 1
	var userNames: [String]
	var chats: [ChatEntry]

	static func load(from url: URL = BackchannelSupport.registryURL) -> ChatRegistry? {
		guard let data = try? Data(contentsOf: url) else { return nil }
		return try? JSONDecoder().decode(ChatRegistry.self, from: data)
	}

	func chat(for url: URL) -> ChatEntry? {
		let canonical = url.canonicalFileURL.path(percentEncoded: false)
		if let exact = chats.first(where: { $0.path == canonical }) {
			return exact
		}
		guard let targetIdentity = FileIdentity(path: canonical) else { return nil }
		return chats.first { entry in
			guard let entryIdentity = FileIdentity(path: entry.path) else { return false }
			return entryIdentity == targetIdentity
		}
	}

	func isUserName(_ name: String, in chat: ChatEntry) -> Bool {
		let trimmed = name.trimmingCharacters(in: .whitespaces).lowercased()
		let allUserNames = Set((userNames + [chat.userName, "User"]).map { $0.lowercased() })
		return allUserNames.contains(trimmed)
	}

	func resolveAgent(named rawName: String, in chat: ChatEntry) -> ResolvedIdentity {
		let trimmed = rawName.trimmingCharacters(in: .whitespaces)
		if trimmed.isBlank {
			return .invalidName("Name cannot be empty.")
		}
		if trimmed.contains(",") {
			return .invalidName("Name cannot contain a comma.")
		}
		if trimmed.contains(where: \.isNewline) {
			return .invalidName("Name cannot contain a line break.")
		}
		if isUserName(trimmed, in: chat) {
			return .forbiddenUserName
		}

		let lower = trimmed.lowercased()
		for collaborator in chat.collaborators {
			let aliases = Set(([collaborator.name] + collaborator.earlierNames).map { $0.lowercased() })
			if aliases.contains(lower) {
				return .collaborator(currentName: collaborator.name, allNames: aliases)
			}
		}

		for removed in chat.removedCollaborators {
			let aliases = Set(([removed.name] + removed.earlierNames).map { $0.lowercased() })
			if aliases.contains(lower) {
				return .removed(currentName: removed.name)
			}
		}

		if chat.collaborators.isEmpty {
			return .adHoc(name: trimmed)
		}

		return .unknownCollaborator(allowed: chat.collaborators.map(\.name))
	}

	/// Maps a sender name recorded in the file to its collaborator's current name, leaving user names untouched.
	func displayName(for fileSender: String, in chat: ChatEntry) -> String {
		if isUserName(fileSender, in: chat) {
			return fileSender
		}
		let lower = fileSender.lowercased()
		for collaborator in chat.collaborators + chat.removedCollaborators {
			if collaborator.earlierNames.contains(where: { $0.lowercased() == lower }) {
				return collaborator.name
			}
		}
		return fileSender
	}
}
