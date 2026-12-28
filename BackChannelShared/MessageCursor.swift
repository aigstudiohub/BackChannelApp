import CryptoKit
import Foundation

/// Position and content fingerprint identifying the exact prefix of a chat file an agent has seen.
nonisolated struct MessageCursor: Equatable, Sendable {
	let count: Int
	let fingerprint: String

	var rawValue: String {
		"\(count):\(fingerprint)"
	}

	init(count: Int, fingerprint: String) {
		self.count = count
		self.fingerprint = fingerprint
	}

	init?(rawValue: String) {
		let parts = rawValue.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
		guard parts.count == 2,
		      let count = Int(parts[0]),
		      count >= 0,
		      parts[1].count == 16,
		      parts[1].allSatisfy({ $0.isHexDigit })
		else { return nil }
		self.count = count
		self.fingerprint = parts[1].lowercased()
	}

	static func atEnd(of transcript: Transcript) -> MessageCursor {
		compute(for: transcript, count: transcript.messages.count)!
	}

	static func compute(for transcript: Transcript, count: Int) -> MessageCursor? {
		guard count >= 0, count <= transcript.messages.count else { return nil }
		var hasher = SHA256()
		hasher.update(data: Data(transcript.introduction.utf8))
		let separator = Data([0])
		for message in transcript.messages[..<count] {
			hasher.update(data: separator)
			hasher.update(data: Data(message.source.utf8))
		}
		let digest = hasher.finalize()
		let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
		return MessageCursor(count: count, fingerprint: hex)
	}

	func matches(_ transcript: Transcript) -> Bool {
		Self.compute(for: transcript, count: count) == self
	}
}

/// Recognizes user-posted control messages that end a discussion or remove an agent.
nonisolated enum ChatControlSignals {
	static func isDiscussionEnded(by message: Transcript.Message, isUser: Bool) -> Bool {
		guard isUser else { return false }
		return message.body.localizedCaseInsensitiveContains("the discussion is over")
	}

	static func isAgentRemoved(by message: Transcript.Message, isUser: Bool, agentNames: Set<String>) -> Bool {
		guard isUser else { return false }
		let body = message.body.lowercased()
		let phrase = "is no longer part of the discussion"
		guard body.contains(phrase) else { return false }
		for name in agentNames where !name.isEmpty {
			let lower = name.lowercased()
			if body.contains("**\(lower) \(phrase)") || body.contains("\(lower) \(phrase)") {
				return true
			}
		}
		return false
	}
}
