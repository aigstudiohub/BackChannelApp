import Foundation

/// What the app remembers about each chat between launches: unsent text, unsent images and how far you've read.
final class ChatMemory {
	nonisolated struct Record: Codable, Equatable {
		var draftText = ""
		var draftImagePaths: [String] = []
		var readCount: Int?
		/// The name you post under in this chat, when it was created here.
		var userName: String?
		var collaborators: [Collaborator]?
		/// Kept because their messages are still in the file, maybe under earlier names.
		var removedCollaborators: [Collaborator]?
		/// Missing in records from before collaborators could be added to any chat. Then only chats created here have them.
		var isCreatedHere: Bool?
		/// The dates of the messages that arrived while the app was watching, by position in the file.
		var messageDates: [Int: RecordedDate]?
		/// Missing means `true` for both.
		var isWatching: Bool?
		var scrollsToNewMessages: Bool?
	}

	static let shared = ChatMemory()

	private let defaults: UserDefaults
	private var records: [String: Record]
	private static let key = "chatRecords"

	init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		records = defaults.data(forKey: Self.key)
			.flatMap { try? JSONDecoder().decode([String: Record].self, from: $0) } ?? [:]
	}

	func record(for url: URL) -> Record {
		records[url.path(percentEncoded: false)] ?? Record()
	}

	func remove(for url: URL) {
		guard records.removeValue(forKey: url.path(percentEncoded: false)) != nil else { return }
		store()
	}

	func save(_ record: Record, for url: URL) {
		let path = url.path(percentEncoded: false)
		guard records[path] != record else { return }
		records[path] = record
		store()
	}

	private func store() {
		if let data = try? JSONEncoder().encode(records) {
			defaults.set(data, forKey: Self.key)
		}
	}
}
