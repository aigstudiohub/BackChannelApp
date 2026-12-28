import Darwin
import Foundation
import MCP

/// Manages joined Backchannel chat sessions and implements the `join`, `post`, and `wait` MCP tools.
actor BackchannelSession {
	private struct JoinedChat {
		let url: URL
		let joinedName: String
		var currentName: String
		var model: String?
		var effort: String?
		var lastMarker: MessageCursor
	}

	private var chats: [String: JoinedChat] = [:]
	private var activeChatPath: String?
	private var activeWaitCount = 0
	private var workingDecayTask: Task<Void, Never>?
	private let statusWriter: AgentStatusWriter

	init(statusWriter: AgentStatusWriter) {
		self.statusWriter = statusWriter
	}

	func shutdown() {
		workingDecayTask?.cancel()
		workingDecayTask = nil
		statusWriter.cleanup()
	}

	private func updateStatus(
		chatPath: String,
		agentName: String,
		state: AgentStatus.State,
		model: String?,
		effort: String?
	) {
		workingDecayTask?.cancel()
		workingDecayTask = nil
		statusWriter.update(chatPath: chatPath, agentName: agentName, state: state, model: model, effort: effort)

		if state == .working {
			workingDecayTask = Task { [weak self] in
				try? await Task.sleep(for: .seconds(300))
				guard !Task.isCancelled, let self else { return }
				await self.decayWorkingStatus(chatPath: chatPath, agentName: agentName, model: model, effort: effort)
			}
		}
	}

	private func decayWorkingStatus(chatPath: String, agentName: String, model: String?, effort: String?) {
		guard activeWaitCount == 0 else { return }
		workingDecayTask = nil
		statusWriter.update(chatPath: chatPath, agentName: agentName, state: .connected, model: model, effort: effort)
	}

	// MARK: - join

	func join(file: String, name: String, model: String? = nil, effort: String? = nil) -> CallTool.Result {
		let url = URL(filePath: file).canonicalFileURL
		let path = url.path(percentEncoded: false)

		guard let registry = ChatRegistry.load() else {
			return errorResult(
				"Backchannel's chat list couldn't be read at \(BackchannelSupport.registryURL.path(percentEncoded: false)). Open Backchannel so it can register your open chats."
			)
		}
		guard let chatEntry = registry.chat(for: url) else {
			return errorResult(
				"\"\(path)\" is not an open chat in Backchannel. Open the file in Backchannel first, then call join again."
			)
		}

		let resolved = registry.resolveAgent(named: name, in: chatEntry)
		let currentName: String
		switch resolved {
			case .collaborator(let resolvedName, _):
				currentName = resolvedName
			case .adHoc(let resolvedName):
				currentName = resolvedName
			case .removed(let resolvedName):
				return errorResult("\(resolvedName) is no longer part of this discussion.")
			case .forbiddenUserName:
				return errorResult("You cannot join as the user's name (\"\(name)\"). Use your own collaborator name.")
			case .unknownCollaborator(let allowed):
				return errorResult(
					"\"\(name)\" is not a collaborator in this chat. Allowed names: \(allowed.joined(separator: ", "))."
				)
			case .invalidName(let reason):
				return errorResult(reason)
		}

		let data: Data
		do {
			data = try ChatFileLock.withSharedLock(on: url) { descriptor in
				try ChatFileLock.readAll(from: descriptor)
			}
		} catch {
			return errorResult("Couldn't read \"\(path)\": \(error.localizedDescription)")
		}

		let transcript = TranscriptParser.parse(ChatFileText.decode(data))
		let marker = MessageCursor.atEnd(of: transcript)

		let cleanModel = Self.normalizedDetail(model)
		let cleanEffort = Self.normalizedDetail(effort)
		chats[path] = JoinedChat(
			url: url,
			joinedName: name.trimmingCharacters(in: .whitespaces),
			currentName: currentName,
			model: cleanModel,
			effort: cleanEffort,
			lastMarker: marker
		)
		activeChatPath = path
		let ended = transcript.messages.contains { message in
			ChatControlSignals.isDiscussionEnded(by: message, isUser: registry.isUserName(message.sender, in: chatEntry))
		}
		updateStatus(
			chatPath: path,
			agentName: currentName,
			state: activeWaitCount > 0 ? .waiting : (ended ? .connected : .working),
			model: cleanModel,
			effort: cleanEffort
		)

		let renamedNote: String? = currentName.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame
			? nil
			: "Note: you were renamed from \"\(name.trimmingCharacters(in: .whitespaces))\" to \"\(currentName)\". Post as \"\(currentName)\"."

		let otherNames = chatEntry.collaborators
			.map(\.name)
			.filter { $0.caseInsensitiveCompare(currentName) != .orderedSame }

		var lines: [String] = [
			"Joined \(path)",
			"Your name: \(currentName)",
			"User: \(chatEntry.userName)",
		]
		if !otherNames.isEmpty {
			lines.append("Other agents: \(otherNames.joined(separator: ", "))")
		}
		lines.append("Marker: \(marker.rawValue)")
		lines.append("Messages: \(transcript.messages.count)")
		if let renamedNote {
			lines.append(renamedNote)
		}

		if ended {
			lines.append("Note: the user has already posted that the discussion is over. Do not call wait unless the user starts a new round.")
		}

		lines.append("")
		lines.append("---")
		lines.append("")
		if !transcript.introduction.isEmpty {
			lines.append(transcript.introduction)
		}
		if !transcript.messages.isEmpty {
			if !transcript.introduction.isEmpty {
				lines.append("")
			}
			for message in transcript.messages {
				lines.append(formatMessage(message, in: chatEntry, registry: registry))
				lines.append("")
			}
		}

		return textResult(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
	}

	// MARK: - post

	func post(message: String, marker rawMarker: String?, headersOnly: Bool, file: String?) -> CallTool.Result {
		let path: String
		var session: JoinedChat
		switch resolveSession(file: file) {
			case .success(let resolved):
				path = resolved.0
				session = resolved.1
			case .failure(let error):
				return errorResult(error.message)
		}

		let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmedMessage.isEmpty else {
			return errorResult("Cannot post an empty message.")
		}

		let cursor: MessageCursor
		switch resolveCursor(rawMarker: rawMarker, fallback: session.lastMarker) {
			case .success(let resolved): cursor = resolved
			case .failure(let error): return errorResult(error.message)
		}

		let safeBody = MessageComposer.body(text: message)
		let postTime = MessagePoster.currentTime()

		enum LockOutcome {
			case conflict(
				registry: ChatRegistry,
				chatEntry: ChatRegistry.ChatEntry,
				currentName: String,
				agentNames: Set<String>,
				others: [Transcript.Message],
				latestMarker: MessageCursor,
				renamedFrom: String?
			)
			case posted(
				registry: ChatRegistry,
				chatEntry: ChatRegistry.ChatEntry,
				currentName: String,
				agentNames: Set<String>,
				beforeCount: Int,
				postedIndex: Int?,
				renamedFrom: String?
			)
			case error(String)
		}

		let outcome: LockOutcome
		do {
			outcome = try ChatFileLock.withExclusiveLock(on: session.url) { descriptor in
				guard let registry = ChatRegistry.load() else {
					return .error("Backchannel's chat list couldn't be read. Open Backchannel and try again.")
				}
				guard let chatEntry = registry.chat(for: session.url) else {
					return .error("This chat is no longer open in Backchannel. Nothing was posted.")
				}

				let identity = self.reResolveIdentity(for: &session, in: chatEntry, registry: registry)
				let currentName: String
				let agentNames: Set<String>
				let renamedFrom: String?
				switch identity {
					case .active(let name, let names, let previous):
						currentName = name
						agentNames = names
						renamedFrom = previous
					case .error(let reason):
						return .error(reason)
				}

				let beforeData = try ChatFileLock.readAll(from: descriptor)
				let beforeTranscript = TranscriptParser.parse(ChatFileText.decode(beforeData))
				guard cursor.matches(beforeTranscript) else {
					return .error(
						"The chat file was edited since your marker (\(cursor.rawValue)), so your position no longer fits. Nothing was posted. Call join again to re-read the chat."
					)
				}

				let newMessages = Array(beforeTranscript.messages[cursor.count...])
				let others = newMessages.filter { !self.isOwnMessage($0, agentNames: agentNames, in: chatEntry, registry: registry) }
				if !others.isEmpty {
					let latestMarker = MessageCursor.atEnd(of: beforeTranscript)
					return .conflict(
						registry: registry,
						chatEntry: chatEntry,
						currentName: currentName,
						agentNames: agentNames,
						others: others,
						latestMarker: latestMarker,
						renamedFrom: renamedFrom
					)
				}

				try MessagePoster.appendNow(sender: currentName, time: postTime, body: safeBody, toDescriptor: descriptor)
				let afterData = try ChatFileLock.readAll(from: descriptor)
				let afterTranscript = TranscriptParser.parse(ChatFileText.decode(afterData))
				let postedIndex = afterTranscript.messages[cursor.count...].lastIndex {
					$0.sender == currentName && $0.time == postTime && $0.body == safeBody
				}
				return .posted(
					registry: registry,
					chatEntry: chatEntry,
					currentName: currentName,
					agentNames: agentNames,
					beforeCount: beforeTranscript.messages.count,
					postedIndex: postedIndex,
					renamedFrom: renamedFrom
				)
			}
		} catch {
			return errorResult("Couldn't post to \"\(path)\": \(error.localizedDescription)")
		}

		// Persist any rename picked up while holding the lock.
		chats[path] = session

		switch outcome {
			case .error(let reason):
				return errorResult(reason)

			case .conflict(let registry, let chatEntry, let currentName, let agentNames, let others, let latestMarker, let renamedFrom):
				let notices = controlNotices(for: others, agentNames: agentNames, in: chatEntry, registry: registry)
				updateStatus(
					chatPath: path,
					agentName: currentName,
					state: activeWaitCount > 0 ? .waiting : (notices.isEmpty ? .working : .connected),
					model: session.model,
					effort: session.effort
				)
				var lines: [String] = []
				if let renamedFrom {
					lines.append("Note: you were renamed from \"\(renamedFrom)\" to \"\(currentName)\".")
				}
				lines.append("Message was NOT posted because \(others.count) new message(s) arrived since your marker.")
				if headersOnly {
					lines.append("Your marker: \(cursor.rawValue) (unchanged because headers_only is true)")
					lines.append("Latest marker: \(latestMarker.rawValue)")
					lines.append("To post without reading these messages, call post again with marker set to \"\(latestMarker.rawValue)\". To read them, call wait with headers_only: false or call join.")
					for notice in notices {
						lines.append(notice)
					}
					lines.append("")
					for message in others {
						lines.append(formatHeader(message, in: chatEntry, registry: registry))
					}
				} else {
					session.lastMarker = latestMarker
					chats[path] = session
					lines.append("Marker: \(latestMarker.rawValue)")
					lines.append("Review the missed messages below and call post again if you still want to reply.")
					for notice in notices {
						lines.append(notice)
					}
					lines.append("")
					for message in others {
						lines.append(formatMessage(message, in: chatEntry, registry: registry))
						lines.append("")
					}
				}
				return textResult(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))

			case .posted(let registry, let chatEntry, let currentName, let agentNames, _, let postedIndex, let renamedFrom):
				updateStatus(
					chatPath: path,
					agentName: currentName,
					state: activeWaitCount > 0 ? .waiting : .connected,
					model: session.model,
					effort: session.effort
				)

				// One fast re-read to detect any unlocked direct writer that slipped in concurrently.
				let postTranscript: Transcript? = try? ChatFileLock.withSharedLock(on: session.url) { descriptor in
					let data = try ChatFileLock.readAll(from: descriptor)
					return TranscriptParser.parse(ChatFileText.decode(data))
				}

				var slippedIn: [Transcript.Message] = []
				var finalMarker = session.lastMarker
				if let postTranscript {
					finalMarker = MessageCursor.atEnd(of: postTranscript)
					var consumedOwnPost = false
					if cursor.count <= postTranscript.messages.count {
						for index in cursor.count..<postTranscript.messages.count {
							let candidate = postTranscript.messages[index]
							if !consumedOwnPost && candidate.sender == currentName && candidate.time == postTime && candidate.body == safeBody {
								consumedOwnPost = true
								continue
							}
							if index == postedIndex && !consumedOwnPost {
								consumedOwnPost = true
								continue
							}
							if !isOwnMessage(candidate, agentNames: agentNames, in: chatEntry, registry: registry) {
								slippedIn.append(candidate)
							}
						}
					}
				}

				var lines: [String] = ["Posted as \(currentName) at \(postTime)."]
				if let renamedFrom {
					lines.append("Note: you were renamed from \"\(renamedFrom)\" to \"\(currentName)\".")
				}

				if slippedIn.isEmpty {
					session.lastMarker = finalMarker
					chats[path] = session
					lines.append("Marker: \(finalMarker.rawValue)")
				} else {
					let notices = controlNotices(for: slippedIn, agentNames: agentNames, in: chatEntry, registry: registry)
					lines.append("Warning: \(slippedIn.count) message(s) from someone writing directly to the file slipped in around the same time.")
					if headersOnly {
						lines.append("Your marker: \(cursor.rawValue) (unchanged because headers_only is true)")
						lines.append("Latest marker: \(finalMarker.rawValue)")
						for notice in notices {
							lines.append(notice)
						}
						lines.append("")
						for message in slippedIn {
							lines.append(formatHeader(message, in: chatEntry, registry: registry))
						}
					} else {
						session.lastMarker = finalMarker
						chats[path] = session
						lines.append("Marker: \(finalMarker.rawValue)")
						for notice in notices {
							lines.append(notice)
						}
						lines.append("")
						for message in slippedIn {
							lines.append(formatMessage(message, in: chatEntry, registry: registry))
							lines.append("")
						}
					}
				}
				return textResult(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
		}
	}

	// MARK: - wait

	func wait(
		marker rawMarker: String?,
		headersOnly: Bool,
		timeoutSeconds: Int?,
		file: String?,
		context: Server.HandlerContext
	) async -> CallTool.Result {
		let path: String
		var session: JoinedChat
		switch resolveSession(file: file) {
			case .success(let resolved):
				path = resolved.0
				session = resolved.1
			case .failure(let error):
				return errorResult(error.message)
		}

		var cursor: MessageCursor
		switch resolveCursor(rawMarker: rawMarker, fallback: session.lastMarker) {
			case .success(let resolved): cursor = resolved
			case .failure(let error): return errorResult(error.message)
		}

		let effectiveTimeout = Self.effectiveTimeout(requested: timeoutSeconds, clientInfo: context.clientInfo)
		let deadline = ContinuousClock.now.advanced(by: .seconds(effectiveTimeout))
		let startTime = ContinuousClock.now

		var exitState: AgentStatus.State = .connected
		activeWaitCount += 1
		updateStatus(
			chatPath: path,
			agentName: session.currentName,
			state: .waiting,
			model: session.model,
			effort: session.effort
		)
		defer {
			activeWaitCount = max(0, activeWaitCount - 1)
			let latest = chats[path] ?? session
			updateStatus(
				chatPath: path,
				agentName: latest.currentName,
				state: activeWaitCount > 0 ? .waiting : exitState,
				model: latest.model,
				effort: latest.effort
			)
		}

		let wake = WakeSignal()
		let monitor = FileChangeMonitor(chatURL: session.url) {
			wake.signal()
		}
		monitor.start()
		defer { monitor.stop() }

		let heartbeatTask = Task {
			while !Task.isCancelled {
				try? await Task.sleep(for: .seconds(20))
				guard !Task.isCancelled else { break }
				let elapsed = Double(startTime.duration(to: .now).components.seconds)
				try? await context.reportProgress(
					min(elapsed, Double(effectiveTimeout)),
					total: Double(effectiveTimeout),
					message: "Waiting for new messages..."
				)
				wake.signal()
			}
		}
		defer { heartbeatTask.cancel() }

		var missingCheckRetried = false

		while !Task.isCancelled {
			guard let registry = ChatRegistry.load() else {
				return textResult("Backchannel's chat list couldn't be read. Stopping wait.")
			}
			guard let chatEntry = registry.chat(for: session.url) else {
				return textResult("This chat is no longer open in Backchannel. Stopping wait.")
			}

			let identity = reResolveIdentity(for: &session, in: chatEntry, registry: registry)
			let currentName: String
			let agentNames: Set<String>
			let renamedFrom: String?
			switch identity {
				case .active(let name, let names, let previous):
					currentName = name
					agentNames = names
					renamedFrom = previous
					if previous != nil {
						chats[path] = session
						updateStatus(
							chatPath: path,
							agentName: currentName,
							state: .waiting,
							model: session.model,
							effort: session.effort
						)
					}
				case .error(let reason):
					return textResult("\(reason) Stopping wait.")
			}

			let data: Data?
			do {
				data = try ChatFileLock.withSharedLock(on: session.url) { descriptor in
					try ChatFileLock.readAll(from: descriptor)
				}
				missingCheckRetried = false
			} catch {
				if !missingCheckRetried {
					missingCheckRetried = true
					try? await Task.sleep(for: .milliseconds(500))
					continue
				}
				switch monitor.findOriginal() {
					case .moved(let newURL):
						return textResult("The chat file was moved to \(newURL.path(percentEncoded: false)). Stopping wait.")
					case .deleted, .unknown:
						return textResult("The chat file was deleted or can no longer be found at \(path). Stopping wait.")
				}
			}

			if let data {
				let transcript = TranscriptParser.parse(ChatFileText.decode(data))
				guard cursor.matches(transcript) else {
					return errorResult(
						"The chat file was edited since your marker (\(cursor.rawValue)), so your position no longer fits. Call join again to re-read the chat."
					)
				}

				let newMessages = Array(transcript.messages[cursor.count...])
				let others = newMessages.filter { !isOwnMessage($0, agentNames: agentNames, in: chatEntry, registry: registry) }
				if !others.isEmpty {
					let latestMarker = MessageCursor.atEnd(of: transcript)
					let notices = controlNotices(for: others, agentNames: agentNames, in: chatEntry, registry: registry)
					if notices.isEmpty {
						exitState = .working
					}
					var lines: [String] = []
					if let renamedFrom {
						lines.append("Note: you were renamed from \"\(renamedFrom)\" to \"\(currentName)\". Post as \"\(currentName)\" from now on.")
					}
					if headersOnly {
						lines.append("\(others.count) new message(s) (headers only; bodies hidden).")
						lines.append("Your marker: \(cursor.rawValue) (unchanged because headers_only is true)")
						lines.append("Latest marker: \(latestMarker.rawValue)")
						for notice in notices {
							lines.append(notice)
						}
						lines.append("")
						for message in others {
							lines.append(formatHeader(message, in: chatEntry, registry: registry))
						}
					} else {
						session.lastMarker = latestMarker
						chats[path] = session
						lines.append("\(others.count) new message(s).")
						lines.append("Marker: \(latestMarker.rawValue)")
						for notice in notices {
							lines.append(notice)
						}
						lines.append("")
						for message in others {
							lines.append(formatMessage(message, in: chatEntry, registry: registry))
							lines.append("")
						}
					}
					return textResult(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
				}

				if newMessages.count > 0 {
					// Only our own messages were added since `cursor`; advance past them and keep waiting.
					cursor = MessageCursor.atEnd(of: transcript)
					if !headersOnly {
						session.lastMarker = cursor
						chats[path] = session
					}
				}
			}

			if ContinuousClock.now >= deadline {
				return textResult("No new messages after \(effectiveTimeout) seconds.\nMarker: \(cursor.rawValue)\nCall wait again to keep listening.")
			}

			await wake.wait(until: deadline)
		}

		return textResult("Wait was cancelled.\nMarker: \(cursor.rawValue)")
	}

	// MARK: - Helpers

	private enum ReResolved {
		case active(currentName: String, allNames: Set<String>, renamedFrom: String?)
		case error(String)
	}

	private struct MessageError: Error {
		let message: String
	}

	private func resolveSession(file: String?) -> Result<(String, JoinedChat), MessageError> {
		if let file, !file.isBlank {
			let canonical = URL(filePath: file).canonicalFileURL.path(percentEncoded: false)
			guard let session = chats[canonical] else {
				return .failure(MessageError(message: "Not joined to \"\(canonical)\". Call join first with the chat file and your name."))
			}
			activeChatPath = canonical
			return .success((canonical, session))
		}
		guard let activeChatPath, let session = chats[activeChatPath] else {
			return .failure(MessageError(message: "Call join first with the chat file and your name."))
		}
		return .success((activeChatPath, session))
	}

	private func resolveCursor(rawMarker: String?, fallback: MessageCursor) -> Result<MessageCursor, MessageError> {
		guard let rawMarker, !rawMarker.isBlank else {
			return .success(fallback)
		}
		guard let parsed = MessageCursor(rawValue: rawMarker.trimmingCharacters(in: .whitespaces)) else {
			return .failure(MessageError(message: "Invalid marker format \"\(rawMarker)\". Use the exact Marker returned by join, post, or wait."))
		}
		return .success(parsed)
	}

	private func reResolveIdentity(
		for session: inout JoinedChat,
		in chatEntry: ChatRegistry.ChatEntry,
		registry: ChatRegistry
	) -> ReResolved {
		let previousName = session.currentName
		switch registry.resolveAgent(named: session.currentName, in: chatEntry) {
			case .collaborator(let currentName, let allNames):
				let renamedFrom = currentName != previousName ? previousName : nil
				session.currentName = currentName
				return .active(currentName: currentName, allNames: allNames, renamedFrom: renamedFrom)
			case .adHoc(let currentName):
				return .active(currentName: currentName, allNames: [currentName.lowercased()], renamedFrom: nil)
			case .removed(let currentName):
				return .error("You (\(currentName)) were removed from this discussion. Stop posting and stop waiting.")
			case .forbiddenUserName:
				return .error("Your name now conflicts with the user's name. Call join again with a different name.")
			case .unknownCollaborator(let allowed):
				// Try re-resolving from the originally joined name in case of an indirect rename.
				if case .collaborator(let currentName, let allNames) = registry.resolveAgent(named: session.joinedName, in: chatEntry) {
					let renamedFrom = currentName != previousName ? previousName : nil
					session.currentName = currentName
					return .active(currentName: currentName, allNames: allNames, renamedFrom: renamedFrom)
				}
				return .error("You (\"\(session.currentName)\") are no longer listed in this chat. Allowed names: \(allowed.joined(separator: ", ")).")
			case .invalidName(let reason):
				return .error(reason)
		}
	}

	private func isOwnMessage(
		_ message: Transcript.Message,
		agentNames: Set<String>,
		in chatEntry: ChatRegistry.ChatEntry,
		registry: ChatRegistry
	) -> Bool {
		let rawLower = message.sender.lowercased()
		if agentNames.contains(rawLower) { return true }
		let displayLower = registry.displayName(for: message.sender, in: chatEntry).lowercased()
		return agentNames.contains(displayLower)
	}

	private func controlNotices(
		for messages: [Transcript.Message],
		agentNames: Set<String>,
		in chatEntry: ChatRegistry.ChatEntry,
		registry: ChatRegistry
	) -> [String] {
		var notices: [String] = []
		let ended = messages.contains {
			ChatControlSignals.isDiscussionEnded(by: $0, isUser: registry.isUserName($0.sender, in: chatEntry))
		}
		if ended {
			notices.append("The user ended the discussion. Do not call wait again.")
		}
		let removed = messages.contains {
			ChatControlSignals.isAgentRemoved(
				by: $0,
				isUser: registry.isUserName($0.sender, in: chatEntry),
				agentNames: agentNames
			)
		}
		if removed {
			notices.append("The user removed you from this discussion. Stop posting and do not call wait again.")
		}
		return notices
	}

	private func formatHeader(
		_ message: Transcript.Message,
		in chatEntry: ChatRegistry.ChatEntry,
		registry: ChatRegistry
	) -> String {
		let display = registry.displayName(for: message.sender, in: chatEntry)
		return MessageHeading.line(sender: display, time: message.time)
	}

	private func formatMessage(
		_ message: Transcript.Message,
		in chatEntry: ChatRegistry.ChatEntry,
		registry: ChatRegistry
	) -> String {
		let display = registry.displayName(for: message.sender, in: chatEntry)
		let heading = MessageHeading.line(sender: display, time: message.time)
		return message.body.isEmpty ? heading : "\(heading)\n\n\(message.body)"
	}

	private static func normalizedDetail(_ value: String?) -> String? {
		guard let value else { return nil }
		let normalized = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
		return normalized.isEmpty ? nil : normalized
	}

	private static func effectiveTimeout(requested: Int?, clientInfo: Implementation?) -> Int {
		if let requested {
			return min(max(requested, 1), 1800)
		}
		if let envValue = ProcessInfo.processInfo.environment["BACKCHANNEL_WAIT_TIMEOUT_SECONDS"],
		   let parsed = Int(envValue),
		   parsed > 0 {
			return min(parsed, 1800)
		}
		if let clientName = clientInfo?.name.lowercased(),
		   clientName.contains("antigravity") || clientName.contains("gemini") {
			return 150
		}
		return 1500
	}

	private func textResult(_ text: String) -> CallTool.Result {
		CallTool.Result(content: [.text(text)], isError: false)
	}

	private func errorResult(_ message: String) -> CallTool.Result {
		CallTool.Result(content: [.text(message)], isError: true)
	}
}
