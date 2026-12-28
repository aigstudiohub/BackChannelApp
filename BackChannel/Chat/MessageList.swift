import SwiftUI

/// The messages, with the notices above them and the input box below.
struct MessageList: View {
	let chat: Chat

	@State private var position = ScrollPosition(idType: Int.self, edge: .bottom)
	@State private var isAtBottom = true
	@State private var scrollPhase = ScrollPhase.idle
	/// The first message that arrived below while the list stayed where it was.
	@State private var firstMessageBelowID: Int?
	/// Whether the list is on its way to a message that you asked to see.
	@State private var isGoingToMessage = false
	/// Whether a smooth scroll to the bottom is currently animating.
	@State private var isAutoScrolling = false
	@State private var autoScrollResetTask: Task<Void, Never>?

	private static let columnWidth: CGFloat = 760
	private static let bottomTolerance: CGFloat = 40

	nonisolated private struct Extent: Equatable {
		let distanceToBottom: CGFloat
		let contentHeight: CGFloat
		let visibleHeight: CGFloat
		let insets: CGFloat

		func hasSameSize(as other: Extent) -> Bool {
			contentHeight == other.contentHeight && visibleHeight == other.visibleHeight && insets == other.insets
		}
	}

	private var newMessageCount: Int {
		let countBelow = firstMessageBelowID.map { chat.agentMessageCount(from: $0) } ?? 0
		return max(chat.unreadCount, countBelow)
	}

	var body: some View {
		ScrollView {
			// Not lazy: a lazy stack guesses the height of messages it hasn't drawn. Messages here can be much taller than the
			// window, so the guess put the bottom of a chat where nothing was drawn until you scrolled.
			VStack(spacing: 26) {
				if let introduction = chat.introduction, !introduction.issueBlocks.isEmpty {
					column {
						IssueRow(
							introduction: introduction, source: chat.brief.issue, userName: chat.userName, canEdit: chat.canPost
						) {
							chat.isEditingBrief = true
						}
					}
				}
				if let introduction = chat.introduction, !introduction.blocks.isEmpty {
					column {
						IntroductionRow(introduction: introduction, canEdit: chat.canPost) {
							chat.isEditingBrief = true
						}
					}
				}
				if chat.messages.isEmpty, chat.hasLoaded || chat.isFileMissing {
					EmptyChatHint(chat: chat)
				}
				ForEach(chat.messages) { message in
					column {
						VStack(spacing: 26) {
							if message.id == chat.firstNewMessageID {
								NewMessagesDivider()
							}
							MessageRow(
								message: message,
								date: chat.date(ofMessage: message.id),
								colorPosition: chat.agentColorPositions[message.sender],
								answeredQuestion: chat.answeredQuestions[message.id],
								questionDate: chat.dateOfQuestion(answeredIn: message.id),
								onShowMessage: scrollToMessage
							)
								.environment(\.findHighlight, chat.find.highlight(for: message.id))
						}
					}
					.onScrollVisibilityChange(threshold: 0.01) { isVisible in
						chat.setMessage(message.id, isVisible: isVisible)
					}
					.onDisappear {
						chat.setMessage(message.id, isVisible: false)
					}
				}
			}
			.scrollTargetLayout()
			.padding(.vertical, 24)
			.frame(maxWidth: .infinity)
			.opacity(chat.notice == .emptied ? 0.55 : 1)
		}
		// Starts over once the file has been read, so that the first position is worked out with the messages in place.
		.id(chat.hasLoaded)
		.scrollPosition($position)
		.defaultScrollAnchor(.bottom, for: .initialOffset)
		.onScrollPhaseChange { _, phase in
			scrollPhase = phase
			if phase == .idle {
				isGoingToMessage = false
				releasePosition()
			}
		}
		.onScrollGeometryChange(for: Extent.self) { geometry in
			Extent(
				distanceToBottom: geometry.contentSize.height - geometry.visibleRect.maxY,
				contentHeight: geometry.contentSize.height,
				visibleHeight: geometry.containerSize.height,
				insets: geometry.contentInsets.top + geometry.contentInsets.bottom
			)
		} action: { oldExtent, newExtent in
			follow(from: oldExtent, to: newExtent)
		}
		.onChange(of: chat.messages.count) { oldCount, newCount in
			// Messages can count as read as soon as they're behind the input box, so the unread count isn't enough here.
			guard !chat.scrollsToNewMessages, oldCount > 0, newCount > oldCount, firstMessageBelowID == nil else { return }
			firstMessageBelowID = chat.firstNewMessageID
		}
		.onChange(of: chat.scrollsToNewMessages) {
			if chat.scrollsToNewMessages {
				scrollToBottom()
			} else {
				releasePosition()
			}
		}
		.onChange(of: chat.sentCount) {
			scrollToBottom()
		}
		.onChange(of: chat.isAnswering) {
			// A position at the bottom edge would pull the list down to the answer.
			if chat.isAnswering {
				stopAutoScrolling()
				position = ScrollPosition(idType: Int.self)
			}
		}
		.onChange(of: chat.find.scrollCount) {
			guard let messageID = chat.find.currentID else { return }
			// Otherwise the list would go straight back to the bottom.
			isAtBottom = false
			scrollToMessage(messageID)
		}
		// Inside the bars, so it sits just above the input box and doesn't move the messages when it comes and goes.
		.overlay(alignment: .bottom) {
			catchUpButton
				.padding(.bottom, 12)
				.animation(.easeOut(duration: 0.15), value: isAtBottom)
		}
		.safeAreaBar(edge: .top) {
			ChatNotices(chat: chat)
				.frame(maxWidth: Self.columnWidth)
				.padding(.horizontal, 24)
		}
		.safeAreaBar(edge: .bottom) {
			VStack(alignment: .leading, spacing: 8) {
				WorkingAgentsBadge(chat: chat)
				Composer(chat: chat)
			}
			.frame(maxWidth: Self.columnWidth)
			.padding(.horizontal, 24)
			.padding(.bottom, 16)
			.animation(.easeOut(duration: 0.15), value: AgentStatusMonitor.shared.workingAgentNames(in: chat))
		}
	}

	@ViewBuilder
	private func column(@ViewBuilder content: () -> some View) -> some View {
		content()
			.frame(maxWidth: Self.columnWidth, alignment: .leading)
			.padding(.horizontal, 24)
			.frame(maxWidth: .infinity)
	}

	/// Shown whenever you're not at the end of the chat. New messages turn the arrow into a button that says so.
	@ViewBuilder
	private var catchUpButton: some View {
		if !isAtBottom, !chat.messages.isEmpty {
			if newMessageCount > 0 {
				newMessagesButton
					.transition(.opacity)
			} else {
				Button(action: scrollToBottom) {
					Label("Scroll to Bottom", systemImage: "arrow.down")
						.labelStyle(.iconOnly)
						.fontWeight(.semibold)
						.frame(width: 20, height: 20)
				}
				.buttonStyle(.glass)
				.buttonBorderShape(.circle)
				.help("Scroll to the latest message")
				.transition(.opacity)
			}
		}
	}

	@ViewBuilder
	private var newMessagesButton: some View {
		Button {
			let firstNewMessageID = chat.firstNewMessageID ?? firstMessageBelowID
			firstMessageBelowID = nil
			if let firstNewMessageID {
				scrollToMessage(firstNewMessageID)
			} else {
				scrollToBottom()
			}
		} label: {
			Label(newMessageCount == 1 ? "1 New Message" : "\(newMessageCount) New Messages", systemImage: "arrow.down")
				.padding(.horizontal, 6)
				.padding(.vertical, 2)
		}
		.buttonStyle(.glass)
	}

	private func scrollToMessage(_ id: ChatMessage.ID) {
		stopAutoScrolling()
		isGoingToMessage = true
		withAnimation { position.scrollTo(id: id, anchor: .top) }
	}

	private func scrollToBottom() {
		smoothScrollToBottom()
	}

	private func smoothScrollToBottom() {
		autoScrollResetTask?.cancel()
		isGoingToMessage = false
		isAtBottom = true
		isAutoScrolling = true
		firstMessageBelowID = nil
		withAnimation(.smooth(duration: 0.35)) {
			position.scrollTo(edge: .bottom)
		}
		autoScrollResetTask = Task {
			try? await Task.sleep(for: .milliseconds(450))
			guard !Task.isCancelled else { return }
			isAutoScrolling = false
		}
	}

	private func stopAutoScrolling() {
		autoScrollResetTask?.cancel()
		autoScrollResetTask = nil
		isAutoScrolling = false
	}

	/// A position at the bottom edge could keep pulling the list down as it grows. This lets go of it.
	private func releasePosition() {
		guard !chat.scrollsToNewMessages, chat.hasLoaded, position.edge != nil else { return }
		position = ScrollPosition(idType: Int.self)
	}

	/// Stays at the bottom when a message arrives or the input box grows, but only if you're there and scrolling to new
	/// messages is on.
	private func follow(from oldExtent: Extent, to newExtent: Extent) {
		if isGoingToMessage, newExtent.hasSameSize(as: oldExtent) {
			// Leaving the end of the chat for that message shouldn't take the list straight back.
			isAtBottom = newExtent.distanceToBottom <= Self.bottomTolerance
			return
		}
		let isScrollingByHand = [.tracking, .interacting, .decelerating].contains(scrollPhase)
		if isScrollingByHand {
			stopAutoScrolling()
		}
		let hasMoved = newExtent.hasSameSize(as: oldExtent) && scrollPhase != .animating
		if newExtent.distanceToBottom <= Self.bottomTolerance {
			stopAutoScrolling()
			isAtBottom = true
			firstMessageBelowID = nil
			if scrollPhase == .idle {
				releasePosition()
			}
		} else if isAutoScrolling {
			if newExtent.contentHeight > oldExtent.contentHeight {
				smoothScrollToBottom()
			}
		} else if hasMoved || isScrollingByHand {
			isAtBottom = false
		} else if !chat.scrollsToNewMessages {
			// While the list is on its way to a message you've sent, it's as good as there.
			if scrollPhase != .animating {
				isAtBottom = false
			}
		} else if chat.isAnswering {
			isAtBottom = false
		} else if isAtBottom {
			if newExtent.contentHeight > oldExtent.contentHeight {
				smoothScrollToBottom()
			} else {
				position.scrollTo(edge: .bottom)
			}
		}
	}
}

/// Says what to do next while a chat has no messages.
private struct EmptyChatHint: View {
	let chat: Chat
	@Environment(\.collaboratorsVisibility) private var collaboratorsVisibility

	var body: some View {
		VStack(spacing: 10) {
			Image(systemName: chat.isFileMissing ? "questionmark.folder" : "bubble.left.and.bubble.right")
				.font(.system(size: 34, weight: .light))
				.foregroundStyle(.tertiary)
				.accessibilityHidden(true)
			Text(chat.isFileMissing ? "This Chat Can’t Be Read" : "No Messages Yet")
				.font(.title3.weight(.semibold))
			Text(explanation)
				.foregroundStyle(.secondary)
				.multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
			if !chat.isFileMissing, chat.isCreatedHere || !chat.collaborators.isEmpty, let collaboratorsVisibility {
				Button(collaboratorsVisibility.wrappedValue ? "Hide Collaborators" : "Show Collaborators") {
					collaboratorsVisibility.wrappedValue.toggle()
				}
				.controlSize(.large)
				.padding(.top, 6)
			}
		}
		.frame(maxWidth: 380)
		.padding(.vertical, 36)
		.padding(.horizontal, 24)
	}

	private var explanation: String {
		if chat.isFileMissing {
			return "The chat file may have been moved or deleted."
		}
		if chat.collaborators.isEmpty {
			if chat.isCreatedHere {
				return "To add an agent, open the Collaborators sidebar and click Add Collaborator."
			}
			return "Messages appear here when someone posts in the file."
		}
		return "To bring in the agents, copy each agent’s prompt from the Collaborators sidebar and paste it into the agent."
	}
}

private struct WorkingAgentsBadge: View {
	let chat: Chat

	var body: some View {
		let names = AgentStatusMonitor.shared.workingAgentNames(in: chat)
		if !names.isEmpty {
			HStack(spacing: 6) {
				ProgressView()
					.controlSize(.mini)
				Text("Working: \(names.joined(separator: ", "))…")
					.font(.caption.weight(.medium))
					.foregroundStyle(.secondary)
					.lineLimit(1)
			}
			.padding(.horizontal, 10)
			.padding(.vertical, 5)
			.background(.regularMaterial, in: .capsule)
			.overlay {
				Capsule().strokeBorder(Color.primary.opacity(0.08))
			}
			.transition(.opacity)
		}
	}
}

private struct NewMessagesDivider: View {
	var body: some View {
		HStack(spacing: 12) {
			line
			Text("New")
				.font(.caption.weight(.semibold))
				.foregroundStyle(.red)
			line
		}
		.accessibilityElement(children: .combine)
	}

	@ViewBuilder
	private var line: some View {
		Rectangle()
			.fill(.red.opacity(0.4))
			.frame(height: 1)
	}
}
