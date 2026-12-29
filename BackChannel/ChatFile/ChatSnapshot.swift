import Foundation

/// One message, parsed and ready to show.
nonisolated struct ChatMessage: Identifiable, Equatable, Sendable {
	/// The message's position in the file. Messages are only ever added at the end, so it doesn't change.
	let id: Int
	/// The name to show. It's different from the one in the file when the sender was renamed.
	var sender: String
	/// The name in the message's heading in the file.
	let fileSender: String
	let time: String
	let body: String
	var source: String
	let blocks: [MarkdownBlock]
}

/// The message that last changed the issue or the rules.
nonisolated struct BriefUpdate: Equatable, Sendable {
	let messageID: ChatMessage.ID
	let time: String
}

nonisolated struct ChatIntroduction: Equatable, Sendable {
	/// The start of the issue, in one line.
	let summary: String
	/// The issue. Empty when the file doesn't have one that can be told apart from the rest.
	let issueBlocks: [MarkdownBlock]
	/// Everything else above the first message, or all of it when `issueBlocks` is empty.
	let blocks: [MarkdownBlock]
	/// When each was last changed, or `nil` when it's as it was at first.
	let issueUpdate: BriefUpdate?
	let rulesUpdate: BriefUpdate?
}

/// A chat file as it was at one moment.
nonisolated struct ChatSnapshot: Equatable, Sendable {
	/// The chat's custom name from its leading `# Heading`, or `nil` when unnamed.
	let name: String?
	let introduction: ChatIntroduction?
	/// The issue and the project's rules, with every update from the messages.
	let brief: ChatBrief
	let messages: [ChatMessage]
	/// When the file last changed, which is about when its last message was written.
	let changeDate: Date

	var isBlank: Bool {
		introduction == nil && messages.isEmpty
	}
}
