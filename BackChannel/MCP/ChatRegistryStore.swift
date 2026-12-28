import Foundation

/// Writes `registry.json` whenever open chats, collaborators, or user names change so MCP helpers enforce chat identity.
@MainActor
final class ChatRegistryStore {
	static let shared = ChatRegistryStore()

	private var lastWritten: ChatRegistry?

	private init() {}

	func sync() {
		let identity = UserIdentity.shared
		let userNames = Array(Set([identity.name, UserIdentity.defaultName] + identity.earlierNames)).sorted()

		let chatEntries = OpenChats.shared.chats.map { chat in
			let collaborators = chat.allCollaborators.map {
				ChatRegistry.CollaboratorEntry(name: $0.chatName, earlierNames: $0.earlierNames)
			}
			let removed = chat.removedCollaborators.map {
				ChatRegistry.CollaboratorEntry(name: $0.chatName, earlierNames: $0.earlierNames)
			}
			return ChatRegistry.ChatEntry(
				path: chat.url.canonicalFileURL.path(percentEncoded: false),
				userName: chat.userName,
				collaborators: collaborators,
				removedCollaborators: removed
			)
		}

		let registry = ChatRegistry(version: 1, userNames: userNames, chats: chatEntries)
		guard registry != lastWritten else { return }

		do {
			try BackchannelSupport.ensureDirectoriesExist()
			let encoder = JSONEncoder()
			encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
			let data = try encoder.encode(registry)
			try data.write(to: BackchannelSupport.registryURL, options: .atomic)
			lastWritten = registry
		} catch {
			// Best-effort sync; next state change or launch retries.
		}
	}
}
