import AppKit
import Combine
import SwiftUI

/// The home screen and every chat in the app.
struct ChatSidebar: View {
	private let openChats = OpenChats.shared
	private let activity = ChatActivity.shared
	private let windows = AppWindows.shared
	/// Goes up when the dates in the list may be out of date.
	@State private var dateRefreshCount = 0

	/// The dates are read again when any of this changes.
	private struct DateRequest: Equatable {
		let urls: Set<URL>
		let messageCounts: [URL: Int]
		let refreshCount: Int
	}

	private var dateRequest: DateRequest {
		var urls: Set<URL> = []
		var messageCounts: [URL: Int] = [:]
		for chat in openChats.chats {
			urls.insert(chat.url)
			messageCounts[chat.url] = chat.messages.count
		}
		return DateRequest(urls: urls, messageCounts: messageCounts, refreshCount: dateRefreshCount)
	}

	private enum Item: Hashable {
		case home
		case chat(Chat.ID)
	}

	/// A click below the chats clears the selection of a list. Here, what the window shows stays selected.
	private var selection: Binding<Item?> {
		Binding {
			openChats.selectedChatID.map { Item.chat($0) } ?? Item.home
		} set: { newItem in
			switch newItem {
				case .home:
					openChats.showHome()
				case .chat(let id):
					if let chat = openChats.chats.first(where: { $0.id == id }) {
						windows.openChat(at: chat.url)
					}
				case nil:
					break
			}
		}
	}

	var body: some View {
		List(selection: selection) {
			Label("Home", systemImage: "house")
				.tag(Item.home)
			chatSection
		}
		.listStyle(.sidebar)
		.safeAreaInset(edge: .bottom, spacing: 0) {
			SidebarSettingsFooter()
		}
		.task(id: dateRequest) {
			await activity.refresh(Array(dateRequest.urls))
		}
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
			dateRefreshCount += 1
		}
		.onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
			dateRefreshCount += 1
		}
	}

	@ViewBuilder
	private var chatSection: some View {
		let chats = activity.sorted(openChats.chats) { $0.url }
		Section {
			if chats.isEmpty {
				Text("No chats")
					.foregroundStyle(.secondary)
					.selectionDisabled()
			}
			ForEach(chats) { chat in
				ChatListRow(chat: chat, changeDate: activity.dates[chat.url])
					.tag(Item.chat(chat.id))
			}
		} header: {
			HStack(spacing: 4) {
				Text("Chats")
				Spacer(minLength: 0)
				IconButton(title: "Open", systemImage: "folder", help: "Open a discussion file") {
					windows.chooseChat()
				}
				IconButton(title: "New Chat", systemImage: "square.and.pencil", help: "Create a chat") {
					windows.showNewChat()
				}
			}
		}
		.collapsible(false)
	}
}

private struct SidebarSettingsFooter: View {
	@State private var isHovering = false

	var body: some View {
		VStack(spacing: 0) {
			Divider()
				.padding(.horizontal, 12)
			SettingsLink {
				Label("Settings…", systemImage: "gearshape")
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.horizontal, 10)
					.padding(.vertical, 7)
					.background(Color.primary.opacity(isHovering ? 0.08 : 0), in: .rect(cornerRadius: 8))
					.contentShape(.rect(cornerRadius: 8))
			}
			.buttonStyle(.plain)
			.foregroundStyle(isHovering ? .primary : .secondary)
			.onHover { isHovering = $0 }
			.animation(.easeOut(duration: 0.12), value: isHovering)
			.padding(.horizontal, 10)
			.padding(.top, 6)
			.padding(.bottom, 10)
			.help("Open Settings")
		}
	}
}

private struct ChatListRow: View {
	let chat: Chat
	let changeDate: Date?
	@State private var isRenaming = false
	@State private var isConfirmingDelete = false

	var body: some View {
		HStack(spacing: 4) {
			ChatRow(
				title: chat.displayTitle,
				subtitle: chat.displaySubtitle,
				url: chat.url,
				isFileMissing: chat.isFileMissing,
				isWatching: chat.isWatching,
				changeDate: changeDate
			)
				.frame(maxWidth: .infinity, alignment: .leading)
			EllipsisMenu(size: 22, help: "Watch, export, close or delete this chat") { actions }
		}
		.badge(chat.badgeCount)
		.contextMenu { actions }
		.renameChatSheet(isPresented: $isRenaming, for: chat)
		.deleteChatConfirmation(isPresented: $isConfirmingDelete, for: chat.url)
	}

	@ViewBuilder
	private var actions: some View {
		OpenElsewhereButtons(chat: chat)
		Divider()
		Button("Rename Chat…") {
			isRenaming = true
		}
		.disabled(!chat.canOpenRename)
		Divider()
		ChatFollowCommands(chat: chat)
		Divider()
		ChatFileButtons(chat: chat)
		Divider()
		Button("Close Chat") {
			OpenChats.shared.close(chat)
		}
		Button("Delete Chat…", role: .destructive) {
			isConfirmingDelete = true
		}
		.disabled(chat.isFileMissing)
	}
}

private struct OpenElsewhereButtons: View {
	let chat: Chat

	var body: some View {
		let openChats = OpenChats.shared
		let isInPane = openChats.columnIDs.contains(chat.id)
		let isInWindow = openChats.separateChatIDs.contains(chat.id)
		Button("Open in New Pane") {
			AppWindows.shared.openChatInNewPane(at: chat.url)
		}
		.disabled(isInPane || !openChats.hasRoomForColumn)
		Button("Open in New Window") {
			AppWindows.shared.openChatInNewWindow(at: chat.url)
		}
		.disabled(isInWindow)
	}
}

/// A chat by its project folder, because most chat files have the same name, with the time the file last changed.
private struct ChatRow: View {
	let title: String
	let subtitle: String
	let url: URL
	let isFileMissing: Bool
	let isWatching: Bool
	let changeDate: Date?

	var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Text(title)
					.fontWeight(.medium)
				Spacer(minLength: 0)
				if !isWatching {
					NotWatchedIcon()
				}
				if isFileMissing {
					Image(systemName: "exclamationmark.triangle.fill")
						.foregroundStyle(.yellow)
						.accessibilityLabel("The file can’t be read")
				} else if let changeDate {
					Text(FileChangeDate.shortLabel(for: changeDate))
						.font(.caption)
						.monospacedDigit()
						.foregroundStyle(.secondary)
						.layoutPriority(1)
				}
			}
			Text(subtitle)
				.font(.caption)
				.foregroundStyle(.secondary)
				.truncationMode(.middle)
		}
		.lineLimit(1)
		.padding(.vertical, 3)
		.help(FileChangeDate.helpText(for: url, changeDate: changeDate))
	}
}
