import AppKit
import SwiftUI

/// What the window shows at launch, and whenever no chat is in it.
struct HomeView: View {
	private let openChats = OpenChats.shared
	private let activity = ChatActivity.shared
	private let windows = AppWindows.shared

	private static let maximumChatCount = 9

	/// The chats with the newest activity.
	private var latestChats: [Chat] {
		let sortedChats = activity.sorted(openChats.chats) { $0.url }
		return Array(sortedChats.prefix(Self.maximumChatCount))
	}

	private var unreadSummary: String? {
		let unreadCounts = openChats.chats.map { $0.badgeCount }.filter { $0 > 0 }
		guard !unreadCounts.isEmpty else { return nil }
		let messageCount = unreadCounts.reduce(0, +)
		let messages = messageCount == 1 ? "1 unread message" : "\(messageCount) unread messages"
		return unreadCounts.count == 1 ? messages : "\(messages) in \(unreadCounts.count) chats"
	}

	var body: some View {
		let chats = latestChats
		ScrollView {
			VStack(alignment: .leading, spacing: 36) {
				welcome
				startCards
				if !chats.isEmpty {
					chatSection(chats)
				}
				HomeAgentsSection()
				Divider()
				steps
			}
			.frame(maxWidth: 860, alignment: .leading)
			.padding(.horizontal, 36)
			.padding(.vertical, 40)
			.frame(maxWidth: .infinity)
		}
		.background(alignment: .top) {
			LinearGradient(colors: [Color.accentColor.opacity(0.1), Color.clear], startPoint: .top, endPoint: .bottom)
				.frame(height: 320)
				.ignoresSafeArea()
		}
		.navigationTitle("Home")
	}

	@ViewBuilder
	private var welcome: some View {
		HStack(spacing: 18) {
			AppMark(size: 68)
			VStack(alignment: .leading, spacing: 5) {
				Text("BackChannel")
					.font(.system(size: 30, weight: .bold))
				Text("You and your agents, working through one issue together.")
					.font(.title3)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
				if let unreadSummary {
					Label(unreadSummary, systemImage: "envelope.badge")
						.font(.callout.weight(.medium))
						.foregroundStyle(.tint)
						.padding(.top, 3)
				}
			}
		}
	}

	@ViewBuilder
	private var startCards: some View {
		HStack(spacing: 14) {
			StartCard(
				title: "New Chat…", detail: "Describe an issue and choose who works on it.", systemImage: "square.and.pencil"
			) {
				windows.showNewChat()
			}
			StartCard(title: "Open…", detail: "Follow a discussion file you already have.", systemImage: "folder") {
				windows.chooseChat()
			}
		}
		.fixedSize(horizontal: false, vertical: true)
	}

	@ViewBuilder
	private func chatSection(_ chats: [Chat]) -> some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("Latest Chats")
				.font(.title3.weight(.semibold))
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14, alignment: .top)], spacing: 14) {
				ForEach(chats) { chat in
					ChatCard(chat: chat, changeDate: activity.dates[chat.url])
				}
			}
		}
	}

	@ViewBuilder
	private var steps: some View {
		VStack(alignment: .leading, spacing: 12) {
			Text("How a Chat Works")
				.font(.title3.weight(.semibold))
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 22, alignment: .top)], alignment: .leading, spacing: 18) {
				Step(
					systemImage: "text.bubble", title: "Describe the issue",
					detail: "BackChannel creates a discussion file in your project."
				)
				Step(
					systemImage: "person.2", title: "Bring in the agents",
					detail: "Copy each agent’s prompt from the Collaborators sidebar and paste it into the agent."
				)
				Step(
					systemImage: "checkmark.seal", title: "Approve the plan",
					detail: "Read along, answer questions, and reply when the plan looks right."
				)
			}
		}
	}
}

private struct StartCard: View {
	let title: LocalizedStringKey
	let detail: LocalizedStringKey
	let systemImage: String
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			HStack(spacing: 14) {
				Image(systemName: systemImage)
					.font(.title2)
					.foregroundStyle(.tint)
					.frame(width: 42, height: 42)
					.background(Color.accentColor.opacity(0.14), in: .rect(cornerRadius: 10))
					.accessibilityHidden(true)
				VStack(alignment: .leading, spacing: 2) {
					Text(title)
						.font(.headline)
					Text(detail)
						.font(.callout)
						.foregroundStyle(.secondary)
						.multilineTextAlignment(.leading)
						.fixedSize(horizontal: false, vertical: true)
				}
				Spacer(minLength: 0)
			}
			.padding(14)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
		}
		.buttonStyle(CardButtonStyle())
	}
}

private struct ChatCard: View {
	let chat: Chat
	let changeDate: Date?
	@State private var isRenaming = false
	@State private var isConfirmingDelete = false

	private var url: URL { chat.url }

	private var messageCountText: String {
		if chat.isFileMissing { return "The file can’t be read" }
		let count = chat.messages.count
		if count == 0 { return "No messages yet" }
		return count == 1 ? "1 message" : "\(count) messages"
	}

	var body: some View {
		Button {
			AppWindows.shared.openChat(at: url)
		} label: {
			VStack(alignment: .leading, spacing: 10) {
				HStack(alignment: .firstTextBaseline) {
					VStack(alignment: .leading, spacing: 2) {
						Text(chat.displayTitle)
							.font(.headline)
						Text(chat.displaySubtitle)
							.font(.caption)
							.foregroundStyle(.secondary)
							.truncationMode(.middle)
					}
					.lineLimit(1)
					Spacer(minLength: 8)
					if !chat.isWatching {
						NotWatchedIcon()
					}
					if let changeDate {
						Text(FileChangeDate.shortLabel(for: changeDate))
							.font(.caption)
							.monospacedDigit()
							.foregroundStyle(.secondary)
					}
				}
				previewText
					.font(.callout)
					.lineLimit(2, reservesSpace: true)
					.multilineTextAlignment(.leading)
				HStack {
					Text(messageCountText)
						.font(.caption)
						.foregroundStyle(.secondary)
					Spacer()
					if chat.badgeCount > 0 {
						Text("\(chat.badgeCount) new")
							.font(.caption.weight(.semibold))
							.monospacedDigit()
							.foregroundStyle(.white)
							.padding(.horizontal, 8)
							.padding(.vertical, 2)
							.background(Color.accentColor, in: .capsule)
					}
				}
			}
			.padding(14)
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.buttonStyle(CardButtonStyle())
		.help(FileChangeDate.helpText(for: url, changeDate: changeDate))
		.contextMenu {
			Button("Open in New Window") {
				AppWindows.shared.openChatInNewWindow(at: url)
			}
			Button("Rename Chat…") {
				isRenaming = true
			}
			.disabled(!chat.canOpenRename)
			Button("Show in Finder") {
				ChatFileActions.showInFinder(url)
			}
			Divider()
			ChatFollowCommands(chat: chat)
			Divider()
			Button("Close Chat") {
				OpenChats.shared.close(chat)
			}
			Button("Delete Chat…", role: .destructive) {
				isConfirmingDelete = true
			}
			.disabled(chat.isFileMissing)
		}
		.renameChatSheet(isPresented: $isRenaming, for: chat)
		.deleteChatConfirmation(isPresented: $isConfirmingDelete, for: url)
	}

	@ViewBuilder
	private var previewText: some View {
		if let message = chat.messages.last, let text = message.previewText {
			Text("\(Text(message.sender).fontWeight(.semibold)): \(text)")
		} else if let issue = chat.introduction?.summary, !issue.isEmpty {
			Text(issue)
				.foregroundStyle(.secondary)
		} else {
			Text(verbatim: " ")
		}
	}
}

private struct HomeAgentsSection: View {
	private let connections = AgentConnectionManager.shared

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			VStack(alignment: .leading, spacing: 4) {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Text("Agents")
						.font(.title3.weight(.semibold))
					SettingsLink {
						Image(systemName: "gearshape")
							.accessibilityLabel("Settings")
					}
					.buttonStyle(.plain)
					.foregroundStyle(.secondary)
					.help("Open Settings")
				}
				Text("Connect your coding agents so they can join, post and wait directly through BackChannel.")
					.font(.callout)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
				let connected = SupportedAgent.allCases.filter { connections.isConnected($0) }
				let available = SupportedAgent.allCases.filter { !connections.isConnected($0) }
				ForEach(connected) { agent in
					HomeAgentCard(agent: agent, connections: connections)
				}
				if !available.isEmpty {
					ConnectAgentCard(available: available, connections: connections)
				}
			}
			if let errorMessage = connections.errorMessage {
				Text(errorMessage)
					.font(.callout)
					.foregroundStyle(.red)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
		.onAppear {
			connections.refresh()
		}
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
			connections.refresh()
		}
	}
}

private struct HomeAgentCard: View {
	let agent: SupportedAgent
	let connections: AgentConnectionManager

	private var isBusy: Bool {
		connections.isBusy(agent)
	}

	var body: some View {
		HStack(alignment: .center, spacing: 12) {
			VStack(alignment: .leading, spacing: 3) {
				HStack(spacing: 6) {
					Circle()
						.fill(Color.green)
						.frame(width: 7, height: 7)
						.accessibilityHidden(true)
					Text(agent.displayName)
						.font(.headline)
				}
				Text("Connected")
					.font(.callout)
					.foregroundStyle(.green)
				Text(agent.settingsDisplayPath)
					.font(.caption)
					.foregroundStyle(.secondary)
					.truncationMode(.middle)
					.lineLimit(1)
			}
			Spacer(minLength: 8)
			Button("Disconnect") {
				Task { await connections.disconnect(agent) }
			}
			.disabled(isBusy)
		}
		.padding(14)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
		.background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 12))
		.overlay {
			RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08))
		}
	}
}

private struct ConnectAgentCard: View {
	let available: [SupportedAgent]
	let connections: AgentConnectionManager
	@State private var pendingAgent: SupportedAgent?

	private var availableNames: String {
		available.map(\.displayName).joined(separator: ", ")
	}

	private var isAnyBusy: Bool {
		available.contains { connections.isBusy($0) }
	}

	var body: some View {
		HStack(alignment: .center, spacing: 12) {
			VStack(alignment: .leading, spacing: 3) {
				HStack(spacing: 6) {
					Image(systemName: "plus.circle")
						.foregroundStyle(.secondary)
						.accessibilityHidden(true)
					Text("Connect Agent")
						.font(.headline)
				}
				Text(availableNames)
					.font(.callout)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			Spacer(minLength: 8)
			if available.count == 1, let single = available.first {
				Button("Connect…") {
					pendingAgent = single
				}
				.disabled(connections.isBusy(single))
			} else {
				Menu("Connect…") {
					ForEach(available) { agent in
						Button(agent.displayName) {
							pendingAgent = agent
						}
						.disabled(connections.isBusy(agent))
					}
				}
				.fixedSize()
				.disabled(isAnyBusy)
			}
		}
		.padding(14)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
		.background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 12))
		.overlay {
			RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08))
		}
		.confirmationDialog(
			pendingAgent.map { "Connect \($0.displayName) to BackChannel?" } ?? "",
			isPresented: Binding(
				get: { pendingAgent != nil },
				set: { if !$0 { pendingAgent = nil } }
			),
			presenting: pendingAgent
		) { agent in
			Button("Connect") {
				Task { await connections.connect(agent) }
			}
			Button("Cancel", role: .cancel) {}
		} message: { agent in
			Text("\(agent.connectDescription) New sessions pick up the change; open ones may need a restart.")
		}
	}
}

private struct Step: View {
	let systemImage: String
	let title: LocalizedStringKey
	let detail: LocalizedStringKey

	var body: some View {
		HStack(alignment: .top, spacing: 12) {
			Image(systemName: systemImage)
				.font(.title3)
				.foregroundStyle(.tint)
				.frame(width: 26)
				.accessibilityHidden(true)
			VStack(alignment: .leading, spacing: 3) {
				Text(title)
					.fontWeight(.semibold)
				Text(detail)
					.font(.callout)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
	}
}
