import Foundation

nonisolated struct ChatFileLoad: Sendable {
	nonisolated enum Outcome: Sendable {
		case loaded(ChatSnapshot)
		case missing
		case unreadable(String)
	}

	let url: URL
	/// Later reads have higher numbers, so an older one can't replace a newer one.
	let sequence: Int
	let outcome: Outcome
}

/// Reads and parses a chat file off the main thread.
actor ChatFileLoader {
	private var sequence = 0
	private var parsedFolder: URL?
	/// The blocks of every text in the last read. Only text that changed is parsed again.
	private var parsedBlocks: [String: [MarkdownBlock]] = [:]

	/// - Parameter userNames: Every name the user posts under, in lowercase. Only the user can change the issue.
	func load(_ url: URL, userNames: Set<String>) -> ChatFileLoad {
		sequence += 1
		return ChatFileLoad(url: url, sequence: sequence, outcome: read(url, userNames: userNames))
	}

	private func read(_ url: URL, userNames: Set<String>) -> ChatFileLoad.Outcome {
		let data: Data
		do {
			data = try Data(contentsOf: url)
		} catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
			return .missing
		} catch {
			return .unreadable(error.localizedDescription)
		}
		let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
		return .loaded(snapshot(
			of: ChatFileText.decode(data),
			folder: url.deletingLastPathComponent(),
			userNames: userNames,
			changeDate: attributes?[.modificationDate] as? Date ?? .now
		))
	}

	private func snapshot(of text: String, folder: URL, userNames: Set<String>, changeDate: Date) -> ChatSnapshot {
		let transcript = TranscriptParser.parse(text)
		var cache = BlockCache(folder: folder, previous: parsedFolder == folder ? parsedBlocks : [:])

		var messages: [ChatMessage] = []
		for (index, message) in transcript.messages.enumerated() {
			messages.append(ChatMessage(
				id: index,
				sender: message.sender,
				fileSender: message.sender,
				time: message.time,
				body: message.body,
				source: message.source,
				blocks: cache.blocks(for: message.body)
			))
		}

		var brief = ChatBrief(introduction: transcript.introduction)
		var issueUpdate: BriefUpdate?
		var rulesUpdate: BriefUpdate?
		for (index, message) in transcript.messages.enumerated() where userNames.contains(message.sender.lowercased()) {
			let changes = brief.apply(messageBody: message.body)
			if changes.includesIssue { issueUpdate = BriefUpdate(messageID: index, time: message.time) }
			if changes.includesRules { rulesUpdate = BriefUpdate(messageID: index, time: message.time) }
		}
		var introductionText = transcript.introduction
		if issueUpdate != nil || rulesUpdate != nil {
			introductionText = brief.replacingBrief(in: introductionText)
		}
		var introduction: ChatIntroduction?
		if !introductionText.isBlank {
			let issueBlocks = brief.issue.isBlank ? [] : cache.blocks(for: brief.issue)
			let otherText = issueBlocks.isEmpty ? introductionText : ChatBrief.removingIssue(from: introductionText)
			let otherBlocks = Self.shownBlocks(of: cache.blocks(for: otherText))
			introduction = ChatIntroduction(
				summary: issueBlocks.previewText ?? Self.summary(of: otherBlocks),
				issueBlocks: issueBlocks,
				blocks: otherBlocks,
				issueUpdate: issueUpdate,
				rulesUpdate: rulesUpdate
			)
		}

		let name = ChatFileTitle.name(in: transcript.introduction)
		parsedBlocks = cache.current
		parsedFolder = folder
		return ChatSnapshot(name: name, introduction: introduction, brief: brief, messages: messages, changeDate: changeDate)
	}

	/// Leaves out the Messages heading at the end, because the messages follow anyway.
	private static func shownBlocks(of blocks: [MarkdownBlock]) -> [MarkdownBlock] {
		guard let lastBlock = blocks.last, isHeading(lastBlock, named: "Messages") else { return blocks }
		return Array(blocks.dropLast())
	}

	/// The first text of the issue or, without an issue, of the whole introduction.
	private static func summary(of blocks: [MarkdownBlock]) -> String {
		let issueHeadingIndex = blocks.firstIndex { isHeading($0, named: "Issue") }
		let start = issueHeadingIndex.map { $0 + 1 } ?? 0
		let firstText = blocks[start...].first { !isHeading($0) && $0.previewText != nil }
		return firstText?.previewText ?? ""
	}

	private static func isHeading(_ block: MarkdownBlock, named name: String? = nil) -> Bool {
		guard case .heading(_, let text) = block.content else { return false }
		guard let name else { return true }
		return String(text.characters).caseInsensitiveCompare(name) == .orderedSame
	}
}

/// Parses the texts of one read, and takes over what the previous read already parsed.
nonisolated private struct BlockCache {
	let folder: URL
	let previous: [String: [MarkdownBlock]]
	private(set) var current: [String: [MarkdownBlock]] = [:]

	init(folder: URL, previous: [String: [MarkdownBlock]]) {
		self.folder = folder
		self.previous = previous
	}

	mutating func blocks(for text: String) -> [MarkdownBlock] {
		if let blocks = current[text] ?? previous[text] {
			current[text] = blocks
			return blocks
		}
		let blocks = MarkdownBlockParser.blocks(from: text, folder: folder)
		// A missing image may turn up later, so its message is looked at again next time.
		if !blocks.contains(where: \.containsMissingImage) {
			current[text] = blocks
		}
		return blocks
	}
}
