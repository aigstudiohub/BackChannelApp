import AppKit
import Foundation
import Observation

/// One open chat: what the file says, what you're writing, and what you've seen.
@Observable
final class Chat: Identifiable {
	/// Identifies a message of yours by what's in the file.
	nonisolated struct SentMessage: Hashable, Identifiable {
		let sender: String
		let time: String
		let body: String

		var id: Self { self }
	}

	let find = ChatFind()
	private(set) var url: URL
	private(set) var name: String?
	private(set) var introduction: ChatIntroduction?
	private(set) var brief = ChatBrief()
	/// Whether the window shows the form for the issue and the project rules.
	var isEditingBrief = false
	/// Whether the window shows the dialog to rename this chat.
	var isRenaming = false
	private(set) var messages: [ChatMessage] = []
	/// When each message was posted, in the same order.
	private(set) var messageDates: [MessageDate] = []
	private(set) var agentColorPositions: [String: Int] = [:]
	/// The question that each answer of yours is for, by the answer's message.
	private(set) var answeredQuestions: [ChatMessage.ID: AnsweredQuestion] = [:]
	private(set) var hasLoaded = false
	private(set) var isFileMissing = false
	private(set) var notice: ChatNotice?
	/// Messages of yours that were in the file and then disappeared from it.
	private(set) var vanishedMessages: [SentMessage] = []

	var draftText = "" {
		didSet { scheduleSave() }
	}
	private(set) var draftImages: [URL] = [] {
		didSet { scheduleSave() }
	}
	private(set) var isPosting = false
	/// The agents this chat was created with, and the ones you've added or edited since.
	private(set) var collaborators: [Collaborator]
	/// Collaborators you've removed. Their messages stay in the chat.
	private(set) var removedCollaborators: [Collaborator]
	/// Whether the file has this app's rules, including the one about question blocks.
	private(set) var isCreatedHere: Bool
	private var chosenUserName: String?
	var composerError: String?
	/// Whether changes to the file are followed. When they aren't, the chat stays as it is until you post or watch it again.
	private(set) var isWatching: Bool
	/// Whether the list moves to each new message, provided you're at the end of the chat.
	var scrollsToNewMessages: Bool {
		didSet { saveNow() }
	}
	/// Goes up with each message you send, so that the list scrolls down to it. Answers to questions don't count.
	private(set) var sentCount = 0
	/// Whether an answer to a question is on its way into the chat. The list stays where it is meanwhile.
	private(set) var isAnswering = false

	/// How many messages, counted from the top, you've seen.
	private(set) var readCount = 0
	/// The message that the "New" divider is above.
	private(set) var firstNewMessageID: Int?
	/// Whether this chat's window is the one you're using.
	var isInFront = false {
		didSet { markVisibleMessagesAsRead() }
	}

	@ObservationIgnored var onUnreadCountChange: () -> Void = {}
	@ObservationIgnored var onWatchingChange: () -> Void = {}
	/// Called with messages from agents once the file has been quiet for a moment.
	@ObservationIgnored var onNewMessages: ([ChatMessage]) -> Void = { _ in }
	@ObservationIgnored var onRead: ([ChatMessage]) -> Void = { _ in }

	@ObservationIgnored private let identity: UserIdentity
	@ObservationIgnored private let memory: ChatMemory
	@ObservationIgnored private let loader = ChatFileLoader()
	@ObservationIgnored private var watcher: ChatFileWatcher?
	@ObservationIgnored private var lastSequence = 0
	@ObservationIgnored private var recordedDates: [Int: RecordedDate]
	/// When you sent each message, for the ones sent since the app was opened.
	@ObservationIgnored private var sentDates: [SentMessage: Date] = [:]
	/// Whether the next messages may have been written a while ago, while nothing was following the file.
	@ObservationIgnored private var isCatchingUp = false
	@ObservationIgnored private var isReloading = false
	@ObservationIgnored private var needsReload = false
	@ObservationIgnored private var visibleMessageIDs: Set<Int> = []
	/// The messages the file had when nothing was missing from it.
	@ObservationIgnored private var knownMessages: [MessageKey: Int] = [:]
	/// How often each message you've sent should be in the file.
	@ObservationIgnored private var expectedMessages: [SentMessage: Int] = [:]
	@ObservationIgnored private var announcedCount = 0
	@ObservationIgnored private var settleTask: Task<Void, Never>?
	@ObservationIgnored private var announceTask: Task<Void, Never>?
	@ObservationIgnored private var answerTask: Task<Void, Never>?
	@ObservationIgnored private var saveTask: Task<Void, Never>?

	nonisolated private struct MessageKey: Hashable {
		let sender: String
		let time: String
	}

	init(url: URL, identity: UserIdentity = .shared, memory: ChatMemory = .shared) {
		self.url = url
		self.identity = identity
		self.memory = memory
		let record = memory.record(for: url)
		collaborators = record.collaborators ?? []
		removedCollaborators = record.removedCollaborators ?? []
		isCreatedHere = record.isCreatedHere ?? (record.collaborators != nil)
		chosenUserName = record.userName
		recordedDates = record.messageDates ?? [:]
		isWatching = record.isWatching ?? true
		scrollsToNewMessages = record.scrollsToNewMessages ?? true
		draftText = record.draftText
		draftImages = record.draftImagePaths
			.filter { FileManager.default.fileExists(atPath: $0) }
			.map { URL(filePath: $0) }
	}

	// MARK: Following the file

	func start() {
		guard watcher == nil else { return }
		watchFile()
		reload()
	}

	func stop() {
		watcher?.stop()
		watcher = nil
		settleTask?.cancel()
		announceTask?.cancel()
		// A chat that's opened again later is followed like any other.
		isWatching = true
		saveNow()
	}

	/// Starts or stops following changes to the file. Starting shows everything that was posted in the meantime.
	func setWatching(_ newValue: Bool) {
		guard newValue != isWatching else { return }
		isWatching = newValue
		if newValue {
			isCatchingUp = true
			watchFile()
			reload()
		} else {
			watcher?.stop()
			watcher = nil
			announceTask?.cancel()
			announcedCount = messages.count
		}
		saveNow()
		onWatchingChange()
	}

	/// Catches up with the file, unless you've stopped watching it.
	func refresh() {
		guard isWatching else { return }
		reload()
	}

	/// Follows the file at another location.
	func follow(_ newURL: URL) {
		saveNow()
		if collaborators.isEmpty {
			let record = memory.record(for: newURL)
			collaborators = record.collaborators ?? []
			removedCollaborators += record.removedCollaborators ?? []
			isCreatedHere = isCreatedHere || (record.isCreatedHere ?? (record.collaborators != nil))
			chosenUserName = record.userName ?? chosenUserName
		}
		url = newURL
		knownMessages = [:]
		expectedMessages = [:]
		settleTask?.cancel()
		notice = nil
		vanishedMessages = []
		saveNow()
		hasLoaded = false
		watchFile()
		reload()
		ChatRegistryStore.shared.sync()
	}

	private func watchFile() {
		watcher?.stop()
		watcher = nil
		guard isWatching else { return }
		let newWatcher = ChatFileWatcher(url: url) { [weak self] in
			self?.reload()
		}
		watcher = newWatcher
		newWatcher.start()
	}

	/// Reads the file again. Several requests during one read lead to a single further read.
	func reload() {
		guard !isReloading else {
			needsReload = true
			return
		}
		isReloading = true
		Task {
			repeat {
				needsReload = false
				await reloadNow()
			} while needsReload
			isReloading = false
		}
	}

	private func reloadNow() async {
		apply(await loader.load(url, userNames: identity.allNames))
	}

	private func apply(_ load: ChatFileLoad) {
		guard load.url == url, load.sequence > lastSequence else { return }
		lastSequence = load.sequence
		switch load.outcome {
			case .missing:
				isFileMissing = true
				isCatchingUp = true
				settle(notice: missingFileNotice, vanished: vanishedMessages)
			case .unreadable(let reason):
				isFileMissing = true
				settle(notice: .unreadable(reason), vanished: vanishedMessages)
			case .loaded(let snapshot):
				isFileMissing = false
				if snapshot.isBlank, !messages.isEmpty {
					settle(notice: .emptied, vanished: vanishedMessages)
				} else {
					show(snapshot)
				}
		}
	}

	private var missingFileNotice: ChatNotice {
		guard hasLoaded else { return .notFound }
		return switch watcher?.findOriginal() {
			case .moved(let newURL) where newURL != url: .moved(newURL)
			case .deleted: .deleted
			default: .notFound
		}
	}

	private func show(_ snapshot: ChatSnapshot) {
		let previousCount = messages.count
		let hadUnreadMessages = unreadCount > 0
		if name != snapshot.name {
			name = snapshot.name
		}
		if introduction != snapshot.introduction {
			introduction = snapshot.introduction
		}
		if brief != snapshot.brief {
			brief = snapshot.brief
		}
		showMessages(snapshot.messages)
		if hasLoaded, isWatching, !isCatchingUp, messages.count > previousCount {
			recordArrival(of: messages[previousCount...])
		}
		isCatchingUp = false
		updateDates(lastChange: snapshot.changeDate)

		if hasLoaded {
			readCount = min(readCount, messages.count)
			if let firstNewMessageID, firstNewMessageID >= messages.count {
				self.firstNewMessageID = nil
			}
			if messages.count > previousCount, !hadUnreadMessages {
				noteArrival(of: messages[previousCount...])
			}
		} else {
			hasLoaded = true
			readCount = min(memory.record(for: url).readCount ?? messages.count, messages.count)
			firstNewMessageID = messages[readCount...].first { !identity.isUser($0.sender) }?.id
			announcedCount = messages.count
		}

		skipOwnMessages()
		markVisibleMessagesAsRead()
		onUnreadCountChange()
		scheduleAnnouncement()
		settle(notice: missingMessagesNotice(), vanished: findVanishedMessages())
		ChatRegistryStore.shared.sync()
	}

	/// Shows the messages under their senders' current names.
	private func showMessages(_ newMessages: [ChatMessage]) {
		let names = senderNames
		let namedMessages = names.isEmpty ? newMessages : newMessages.map { message in
			let name = names.name(for: message.fileSender)
			guard name != message.sender else { return message }
			var message = message
			message.sender = name
			message.source = names.source(message.source, renamedTo: name)
			return message
		}
		guard messages != namedMessages else { return }
		messages = namedMessages
		let agentNames = messages.map(\.sender).filter { !identity.isUser($0) }
		agentColorPositions = AgentColors.assign(to: agentNames)
		answeredQuestions = findAnsweredQuestions(names: names)
	}

	private func findAnsweredQuestions(names: SenderNames) -> [ChatMessage.ID: AnsweredQuestion] {
		var found: [ChatMessage.ID: AnsweredQuestion] = [:]
		var questionMessages: [ChatMessage] = []
		for message in messages {
			if !identity.isUser(message.sender) {
				if !message.blocks.questions.isEmpty {
					questionMessages.append(message)
				}
			} else if message.body.hasPrefix(">") {
				found[message.id] = AnsweredQuestion(answer: message, earlierMessages: questionMessages, senderNames: names)
			}
		}
		return found
	}

	// MARK: Dates

	func date(ofMessage id: ChatMessage.ID) -> MessageDate? {
		messageDates.indices.contains(id) ? messageDates[id] : nil
	}

	func dateOfQuestion(answeredIn id: ChatMessage.ID) -> MessageDate? {
		guard let messageID = answeredQuestions[id]?.messageID else { return nil }
		return date(ofMessage: messageID)
	}

	func dateSent(_ message: SentMessage) -> Date? {
		sentDates[message]
	}

	private func recordArrival(of newMessages: some Sequence<ChatMessage>) {
		for message in newMessages {
			recordedDates[message.id] = RecordedDate(sender: message.fileSender, time: message.time, arrival: .now)
		}
		scheduleSave()
	}

	private func updateDates(lastChange: Date) {
		let newDates = MessageDates.dates(of: messages, recorded: recordedDates, lastChange: lastChange)
		if newDates != messageDates {
			messageDates = newDates
		}
	}

	/// Moves the "New" divider, unless you're watching the messages arrive.
	private func noteArrival(of newMessages: ArraySlice<ChatMessage>) {
		guard let firstNew = newMessages.first(where: { !identity.isUser($0.sender) }) else { return }
		let isWatchingEnd = scrollsToNewMessages && isInFront && (firstNew.id == 0 || visibleMessageIDs.contains(firstNew.id - 1))
		firstNewMessageID = isWatchingEnd ? nil : firstNew.id
	}

	// MARK: Collaborators

	/// The name you post under in this chat.
	var userName: String {
		chosenUserName ?? identity.name
	}

	/// The names to show for collaborators that were renamed.
	var senderNames: SenderNames {
		SenderNames(of: collaborators + removedCollaborators, userNames: identity.allNames)
	}

	/// The agents you've added, then any others that have posted, without the ones you've removed. No two have the same name.
	var allCollaborators: [Collaborator] {
		var all = collaborators
		for message in messages where !identity.isUser(message.sender) {
			if !(all + removedCollaborators).contains(where: { $0.isNamed(message.sender) }) {
				all.append(Collaborator(name: message.sender))
			}
		}
		return all
	}

	func hasPosted(_ collaborator: Collaborator) -> Bool {
		messages.contains { collaborator.isNamed($0.sender) }
	}

	func lastPostDate(for collaborator: Collaborator) -> MessageDate? {
		guard let message = messages.last(where: { collaborator.isNamed($0.sender) }) else { return nil }
		return date(ofMessage: message.id)
	}

	/// Fills in empty `model` and `effort` fields from details an agent reported when joining over MCP.
	/// Never overwrites details the user has already entered.
	func applyReportedDetails(for agentName: String, model: String?, effort: String?) {
		let cleanModel = model?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
		let cleanEffort = effort?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
		let hasModel = cleanModel.map { !$0.isEmpty } ?? false
		let hasEffort = cleanEffort.map { !$0.isEmpty } ?? false
		guard hasModel || hasEffort else { return }

		let trimmedName = agentName.trimmingCharacters(in: .whitespaces)
		guard !trimmedName.isEmpty, !identity.isUser(trimmedName) else { return }
		let isRemoved = removedCollaborators.contains { removed in
			removed.isNamed(trimmedName) || removed.earlierNames.contains { $0.caseInsensitiveCompare(trimmedName) == .orderedSame }
		}
		guard !isRemoved else { return }

		if let index = collaborators.firstIndex(where: { collaborator in
			collaborator.isNamed(trimmedName) || collaborator.earlierNames.contains { $0.caseInsensitiveCompare(trimmedName) == .orderedSame }
		}) {
			var updated = collaborators[index]
			var didChange = false
			if updated.model.isBlank, let cleanModel, !cleanModel.isEmpty {
				updated.model = cleanModel
				didChange = true
			}
			if updated.effort.isBlank, let cleanEffort, !cleanEffort.isEmpty {
				updated.effort = cleanEffort
				didChange = true
			}
			if didChange {
				collaborators[index] = updated
				saveNow()
			}
		} else {
			collaborators.append(Collaborator(name: trimmedName, model: cleanModel ?? "", effort: cleanEffort ?? ""))
			saveNow()
		}
	}

	/// What an entry becomes in this chat, or `nil` when its name is taken.
	///
	/// - Parameter original: The collaborator the entry is an edit of, or `nil` for a new one.
	func resolved(_ entry: Collaborator, replacing original: Collaborator?) -> Collaborator? {
		let entry = entry.trimmed
		if let original, entry.name == original.trimmedName, entry.canBeNamed(original.chatName) {
			return entry
		}
		var others = allCollaborators.filter { $0.chatName != original?.chatName }
		if original != nil {
			// A new collaborator can have the name of a removed one, which brings that one back.
			others += removedCollaborators
		}
		let takenNames = identity.allNames.union([userName.lowercased()]).union(others.flatMap(\.reservedNames))
		guard var collaborator = entry.withName(notIn: takenNames) else { return nil }

		var earlierNames = original?.earlierNames ?? []
		if let original {
			earlierNames.append(original.chatName)
		} else {
			for removed in removedCollaborators where removed.reservedNames.contains(collaborator.chatName.lowercased()) {
				earlierNames += removed.earlierNames + [removed.chatName]
			}
		}
		collaborator.earlierNames = earlierNames.filter { $0 != collaborator.chatName }
		return collaborator
	}

	/// The message that tells the agents about a new or changed collaborator, or `nil` when they don't need to know.
	func announcement(of collaborator: Collaborator, replacing original: Collaborator?) -> String? {
		let name = collaborator.chatName
		let heading = "`### \(name), HH:MM`"
		guard let original else {
			var text = "**\(name) joins the discussion.**"
			if !collaborator.modelAndEffort.isEmpty {
				text += " Model: \(collaborator.modelAndEffort)."
			}
			if !collaborator.role.isEmpty {
				text += " Role: \(collaborator.role)"
			}
			return text
		}
		var parts: [String] = []
		if name != original.chatName {
			parts.append("**\(original.chatName) is now named \(name).** \(name), start your messages with \(heading) from now on. Everyone else, use the new name. Messages from \(original.chatName) are from \(name).")
		}
		if collaborator.role != original.trimmed.role {
			parts.append(collaborator.role.isEmpty ? "**\(name) no longer has a set role.**" : "**\(name) has a new role:** \(collaborator.role)")
		}
		return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
	}

	/// Adds a collaborator, or changes one. The agents are told first, so that nothing changes here when that fails.
	func save(_ entry: Collaborator, replacing original: Collaborator?) async -> Bool {
		guard let collaborator = resolved(entry, replacing: original) else {
			composerError = "“\(entry.trimmedName)” is already used in this chat."
			return false
		}
		if let message = announcement(of: collaborator, replacing: original) {
			guard await post(message) else { return false }
		}
		if let index = collaborators.firstIndex(where: { $0.chatName == original?.chatName }) {
			collaborators[index] = collaborator
		} else {
			collaborators.append(collaborator)
		}
		if original == nil {
			let name = collaborator.chatName.lowercased()
			removedCollaborators.removeAll { $0.reservedNames.contains(name) }
		}
		showMessages(messages)
		saveNow()
		ChatRegistryStore.shared.sync()
		if let original {
			EarlierCollaborators.shared.replace(original, with: collaborator.withoutChatNames)
		} else {
			EarlierCollaborators.shared.add([collaborator.withoutChatNames])
		}
		return true
	}

	/// Removes a collaborator and tells the agents. Its messages stay.
	func remove(_ collaborator: Collaborator) async -> Bool {
		let name = collaborator.chatName
		guard await post(
			"**\(name) is no longer part of the discussion.** \(name), stop posting and stop waiting for messages. Everyone else, don’t wait for \(name)."
		) else { return false }
		collaborators.removeAll { $0.chatName == name }
		removedCollaborators.append(collaborator)
		saveNow()
		ChatRegistryStore.shared.sync()
		return true
	}

	// MARK: Notices

	/// What's fine again is cleared at once. A problem has to last half a second, because some editors save by emptying
	/// or removing the file for an instant.
	private func settle(notice newNotice: ChatNotice?, vanished: [SentMessage]) {
		settleTask?.cancel()
		if newNotice == nil { notice = nil }
		if vanished.isEmpty { vanishedMessages = [] }
		guard newNotice != notice || vanished != vanishedMessages else { return }
		settleTask = Task { [weak self] in
			try? await Task.sleep(for: .milliseconds(500))
			guard !Task.isCancelled, let self else { return }
			notice = newNotice
			vanishedMessages = vanished
		}
	}

	private func missingMessagesNotice() -> ChatNotice? {
		let currentMessages = countOfEach(messages.map { MessageKey(sender: $0.fileSender, time: $0.time) })
		let missingCount = knownMessages.reduce(0) { total, known in
			total + max(0, known.value - currentMessages[known.key, default: 0])
		}
		guard missingCount > 0 else {
			knownMessages = currentMessages
			return nil
		}
		return .shortened(missingCount: missingCount)
	}

	private func countOfEach<Element: Hashable>(_ elements: [Element]) -> [Element: Int] {
		elements.reduce(into: [:]) { counts, element in counts[element, default: 0] += 1 }
	}

	func dismissNotice() {
		notice = nil
		knownMessages = countOfEach(messages.map { MessageKey(sender: $0.fileSender, time: $0.time) })
	}

	// MARK: Reading

	var unreadCount: Int {
		messages[min(readCount, messages.count)...].count { !identity.isUser($0.sender) }
	}

	/// The unread messages to count in the sidebar, the Dock and the home screen. A chat you've stopped watching has none.
	var badgeCount: Int {
		isWatching ? unreadCount : 0
	}

	/// How many messages from agents there are, starting with this one.
	func agentMessageCount(from id: Int) -> Int {
		messages[min(id, messages.count)...].count { !identity.isUser($0.sender) }
	}

	func setMessage(_ id: Int, isVisible: Bool) {
		if isVisible {
			visibleMessageIDs.insert(id)
			markVisibleMessagesAsRead()
		} else {
			visibleMessageIDs.remove(id)
		}
	}

	private func markVisibleMessagesAsRead() {
		guard isInFront, notice != .emptied, let lastVisibleID = visibleMessageIDs.filter({ $0 < messages.count }).max() else {
			return
		}
		markAsRead(upTo: lastVisibleID + 1)
	}

	private func markAsRead(upTo count: Int) {
		guard count > readCount, count <= messages.count else { return }
		let newlyRead = Array(messages[readCount..<count])
		readCount = count
		skipOwnMessages()
		onRead(newlyRead)
		onUnreadCountChange()
		scheduleSave()
	}

	private func skipOwnMessages() {
		while readCount < messages.count, identity.isUser(messages[readCount].sender) {
			readCount += 1
		}
	}

	private func scheduleAnnouncement() {
		announceTask?.cancel()
		guard isWatching else {
			announcedCount = messages.count
			return
		}
		announcedCount = min(announcedCount, messages.count)
		guard announcedCount < messages.count else { return }
		// Lets a message that's still being written finish.
		announceTask = Task { [weak self] in
			try? await Task.sleep(for: .seconds(1))
			guard !Task.isCancelled, let self else { return }
			let newMessages = messages[min(announcedCount, messages.count)...].filter { !self.identity.isUser($0.sender) }
			announcedCount = messages.count
			if !newMessages.isEmpty {
				onNewMessages(newMessages)
			}
		}
	}

	// MARK: Posting

	/// The last message from someone else, which is what an approval refers to.
	var canPost: Bool {
		hasLoaded && !isFileMissing && !isPosting
	}

	var canSendDraft: Bool {
		canPost && !(draftText.isBlank && draftImages.isEmpty)
	}

	func sendDraft() async {
		guard canSendDraft else { return }
		let body = MessageComposer.body(text: draftText, images: draftImages)
		if await post(body) {
			draftText = ""
			draftImages = []
			saveNow()
		}
	}

	func endDiscussion() async {
		await post("The discussion is over. You can stop waiting for messages.")
	}

	/// The project folder's name.
	var folderName: String {
		url.deletingLastPathComponent().lastPathComponent
	}

	/// The primary title shown for this chat: its custom name, or the project folder when unnamed.
	var displayTitle: String {
		name ?? folderName
	}

	/// The secondary line shown under `displayTitle`: `"ProjectFolder · File.md"` when named, or `"File.md"` when unnamed.
	var displaySubtitle: String {
		if name != nil {
			"\(folderName) · \(url.lastPathComponent)"
		} else {
			url.lastPathComponent
		}
	}

	/// Whether any MCP agent is currently connected to this chat.
	var hasConnectedAgents: Bool {
		AgentStatusMonitor.shared.hasConnectedAgents(in: self)
	}

	/// Whether the rename dialog can be opened for this chat.
	var canOpenRename: Bool {
		hasLoaded && !isFileMissing
	}

	func rename(to newName: String) async throws {
		guard !isPosting else { throw ChatFileTitle.Failure.busy }
		guard !hasConnectedAgents else { throw ChatFileTitle.Failure.agentsConnected }
		try await ChatFileTitle.rename(to: newName, in: url)
		await reloadNow()
	}

	/// Posts what's different in the issue and the project rules.
	func update(_ newBrief: ChatBrief) async -> Bool {
		guard let message = brief.updateMessage(to: newBrief) else { return true }
		return await post(message)
	}

	/// Posts your answer to a question from an agent. The answer says who asked and quotes the question, so that
	/// it's clear what it's for.
	@discardableResult
	func answer(
		_ question: ChatQuestion, askedIn messageID: ChatMessage.ID, choosing options: [String], comment: String
	) async -> Bool {
		guard messages.indices.contains(messageID) else { return false }
		let questionMessage = messages[messageID]
		let reference = AnswerReference(asker: questionMessage.sender, time: questionMessage.time)
		answerTask?.cancel()
		isAnswering = true
		let body = MessageComposer.body(text: question.answerText(to: reference, choosing: options, comment: comment))
		let wasPosted = await post(body, scrollsToEnd: false)
		// The question card changes its height once this returns, and that shouldn't move the list either.
		answerTask = Task { [weak self] in
			try? await Task.sleep(for: .milliseconds(300))
			guard !Task.isCancelled else { return }
			self?.isAnswering = false
		}
		return wasPosted
	}

	/// Your last answer to a question, or `nil` when you haven't answered it.
	func answer(to question: ChatQuestion, askedIn messageID: Int) -> String? {
		guard messageID + 1 < messages.count else { return nil }
		return messages[(messageID + 1)...].reversed().lazy
			.filter { self.identity.isUser($0.sender) && self.canAnswer($0, messageID: messageID) }
			.compactMap { question.answer(in: $0.body) }
			.first
	}

	/// Whether an answer can be for a question in this message. Two agents can ask the same thing, so an answer that names
	/// one of them isn't for the other.
	private func canAnswer(_ answer: ChatMessage, messageID: ChatMessage.ID) -> Bool {
		guard let answered = answeredQuestions[answer.id], answered.isNamedInMessage else { return true }
		return answered.messageID == messageID
	}

	func postAgain(_ message: SentMessage) async {
		if await post(message.body) {
			dismissVanished(message)
		}
	}

	func dismissVanished(_ message: SentMessage) {
		vanishedMessages.removeAll { $0 == message }
		expectedMessages[message] = countInFile(of: message)
	}

	/// Adds a message to the file. Returns `true` once it's been read back from there.
	@discardableResult
	private func post(_ body: String, scrollsToEnd: Bool = true) async -> Bool {
		guard !isPosting else { return false }
		isPosting = true
		defer { isPosting = false }
		composerError = nil

		await reloadNow()
		guard !isFileMissing else {
			composerError = "The message wasn’t sent because the file can’t be found."
			return false
		}

		let sendDate = Date.now
		let message = SentMessage(sender: userName, time: Self.currentTime(at: sendDate), body: body)
		let previousCount = countInFile(of: message)
		do {
			try await MessagePoster.append(sender: message.sender, time: message.time, body: body, to: url)
		} catch {
			composerError = error.localizedDescription
			return false
		}

		for _ in 0..<10 {
			await reloadNow()
			let count = countInFile(of: message)
			if count > previousCount {
				expectedMessages[message] = count
				noteDate(of: message, sentAt: sendDate)
				if scrollsToEnd {
					firstNewMessageID = nil
					sentCount += 1
				}
				return true
			}
			try? await Task.sleep(for: .milliseconds(100))
		}
		composerError = "The message was written, but it can’t be found in the file. Check the file before you send the message again."
		return false
	}

	/// Keeps the date of a message of yours. It's known even when the chat isn't watched.
	private func noteDate(of message: SentMessage, sentAt date: Date) {
		sentDates[message] = date
		guard let newMessage = messages.last(where: {
			$0.sender == message.sender && $0.time == message.time && $0.body == message.body
		}) else { return }
		recordedDates[newMessage.id] = RecordedDate(sender: newMessage.fileSender, time: newMessage.time, arrival: date)
		updateDates(lastChange: date)
		scheduleSave()
	}

	private func countInFile(of message: SentMessage) -> Int {
		messages.count { $0.sender == message.sender && $0.time == message.time && $0.body == message.body }
	}

	private func findVanishedMessages() -> [SentMessage] {
		expectedMessages
			.filter { countInFile(of: $0.key) < $0.value }
			.map(\.key)
			.sorted { ($0.time, $0.body) < ($1.time, $1.body) }
	}

	static func currentTime(at date: Date = .now) -> String {
		MessagePoster.currentTime(at: date)
	}

	// MARK: Images

	func attach(_ images: [PastedImage]) async {
		composerError = nil
		guard !isFileMissing else {
			composerError = "The image wasn’t added because the chat file can’t be found."
			return
		}
		for image in images {
			do {
				draftImages.append(try await ImageStore.save(image, for: url))
			} catch {
				composerError = "The image wasn’t added. \(error.localizedDescription)"
			}
		}
	}

	func removeDraftImage(_ image: URL) {
		draftImages.removeAll { $0 == image }
		ImageStore.delete(image, for: url)
	}

	// MARK: Memory

	private func scheduleSave() {
		saveTask?.cancel()
		saveTask = Task { [weak self] in
			try? await Task.sleep(for: .milliseconds(500))
			guard !Task.isCancelled else { return }
			self?.saveNow()
		}
	}

	func saveNow() {
		saveTask?.cancel()
		var record = memory.record(for: url)
		record.draftText = draftText
		record.draftImagePaths = draftImages.map { $0.path(percentEncoded: false) }
		record.userName = chosenUserName
		record.collaborators = collaborators.isEmpty ? nil : collaborators
		record.removedCollaborators = removedCollaborators.isEmpty ? nil : removedCollaborators
		record.isCreatedHere = isCreatedHere
		record.messageDates = recordedDates.isEmpty ? nil : recordedDates
		record.isWatching = isWatching ? nil : false
		record.scrollsToNewMessages = scrollsToNewMessages ? nil : false
		if hasLoaded {
			record.readCount = readCount
		}
		memory.save(record, for: url)
	}
}
