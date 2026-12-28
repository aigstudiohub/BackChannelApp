import Foundation

/// A chat as a Claude Code session log, with one JSON object per line. AI Session Viewer reads this format.
nonisolated struct ConversationExport: Sendable {
	nonisolated struct Message: Sendable {
		let sender: String
		let date: Date
		let text: String
		let isFromUser: Bool
	}

	let title: String
	let messages: [Message]

	@concurrent
	func write(to destination: URL) async throws {
		try data().write(to: destination, options: .atomic)
	}

	func data() throws -> Data {
		let sessionID = Self.makeID()
		// The format has only "user" and "assistant", so with several agents each message has to say who wrote it.
		let agentNames = Set(messages.filter { !$0.isFromUser }.map { $0.sender.lowercased() })
		let hasSeveralAgents = agentNames.count > 1

		let encoder = JSONEncoder()
		encoder.outputFormatting = .withoutEscapingSlashes
		var lines = [try encoder.encode(TitleEntry(customTitle: title, sessionId: sessionID))]
		var previousID: String?
		for message in messages {
			let id = Self.makeID()
			let timestamp = message.date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
			if message.isFromUser {
				lines.append(try encoder.encode(Entry(
					type: "user", uuid: id, parentUuid: previousID, sessionId: sessionID, timestamp: timestamp,
					message: UserContent(content: message.text)
				)))
			} else {
				let text = hasSeveralAgents ? "**\(message.sender)**\n\n\(message.text)" : message.text
				lines.append(try encoder.encode(Entry(
					type: "assistant", uuid: id, parentUuid: previousID, sessionId: sessionID, timestamp: timestamp,
					message: AgentContent(id: "msg_\(id)", model: hasSeveralAgents ? nil : message.sender, content: [TextBlock(text: text)])
				)))
			}
			previousID = id
		}
		return lines.reduce(into: Data()) { data, line in
			data.append(line)
			data.append(0x0A)
		}
	}

	private static func makeID() -> String {
		UUID().uuidString.lowercased()
	}

	// MARK: Lines

	nonisolated private struct TitleEntry: Encodable {
		let type = "custom-title"
		let customTitle: String
		let sessionId: String
	}

	nonisolated private struct Entry<Content: Encodable>: Encodable {
		let type: String
		let uuid: String
		let parentUuid: String?
		let sessionId: String
		let timestamp: String
		let isSidechain = false
		let message: Content
	}

	nonisolated private struct UserContent: Encodable {
		let role = "user"
		let content: String
	}

	nonisolated private struct AgentContent: Encodable {
		let id: String
		let type = "message"
		let role = "assistant"
		let model: String?
		let content: [TextBlock]
	}

	nonisolated private struct TextBlock: Encodable {
		let type = "text"
		let text: String
	}
}
