import AppKit
import Observation

/// Every chat in the app, until you close it. They're watched for new messages, whichever one the window shows, except
/// for those you've stopped watching.
@Observable
final class OpenChats {
	static let shared = OpenChats()

	private(set) var chats: [Chat] = []
	/// The chats shown side by side, from left to right.
	private(set) var columnIDs: [Chat.ID] = []
	/// The chats that have a window of their own. They're never in a column at the same time.
	private(set) var separateChatIDs: Set<Chat.ID> = []
	/// The chat you're working in in the main window. It's always in a column. When it's `nil`, the window shows the home screen.
	var selectedChatID: Chat.ID? {
		didSet {
			guard selectedChatID != oldValue else { return }
			if let selectedChatID, !columnIDs.contains(selectedChatID) {
				if let index = columnIDs.firstIndex(where: { $0 == oldValue }) {
					columnIDs[index] = selectedChatID
				} else {
					columnIDs.append(selectedChatID)
				}
			}
			updateFrontChat()
		}
	}

	var selectedChat: Chat? {
		chats.first { $0.id == selectedChatID }
	}

	var columns: [Chat] {
		columnIDs.compactMap { id in chats.first { $0.id == id } }
	}

	var hasRoomForColumn: Bool {
		columnIDs.count < Self.maximumColumnCount
	}

	/// The main window.
	@ObservationIgnored private(set) weak var window: NSWindow?
	@ObservationIgnored private var separateWindows: [Chat.ID: WindowReference] = [:]
	@ObservationIgnored private let defaults: UserDefaults
	/// Keeps App Nap from delaying file events while a chat is watched.
	@ObservationIgnored private var activity: (any NSObjectProtocol)?

	private struct WindowReference {
		weak var window: NSWindow?
	}

	private static let maximumColumnCount = 3
	private static let openPathsKey = "openChatPaths"

	private init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		let center = NotificationCenter.default
		for name in [
			NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
			NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification,
			NSApplication.didResignActiveNotification,
		] {
			center.addObserver(self, selector: #selector(windowFocusDidChange), name: name, object: nil)
		}
		center.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: nil)
		center.addObserver(
			self, selector: #selector(applicationDidBecomeActive), name: NSApplication.didBecomeActiveNotification, object: nil
		)
		center.addObserver(
			self, selector: #selector(applicationWillTerminate), name: NSApplication.willTerminateNotification, object: nil
		)
	}

	/// Follows the chats that were in the app when you last quit. The window starts at the home screen, not in one of them.
	func restore() {
		for path in defaults.stringArray(forKey: Self.openPathsKey) ?? [] {
			follow(fileAt: URL(filePath: path))
		}
	}

	/// Takes every chat out of the main window. All of them stay open.
	func showHome() {
		columnIDs = []
		selectedChatID = nil
		updateFrontChat()
	}

	/// Opens a chat, unless it's open already, and shows it in the main window.
	func open(_ url: URL) {
		let chat = follow(fileAt: url)
		separateChatIDs.remove(chat.id)
		selectedChatID = chat.id
		save()
	}

	/// Shows a chat next to the one you're working in, and opens it when it isn't open yet.
	func openToSide(_ url: URL) {
		let chat = follow(fileAt: url)
		separateChatIDs.remove(chat.id)
		if !columnIDs.contains(chat.id), hasRoomForColumn {
			let selectedIndex = columnIDs.firstIndex { $0 == selectedChatID }
			columnIDs.insert(chat.id, at: selectedIndex.map { $0 + 1 } ?? columnIDs.count)
		}
		selectedChatID = chat.id
		save()
	}

	/// Makes room for a chat in a window of its own.
	func openSeparately(_ url: URL) {
		let chat = follow(fileAt: url)
		separateChatIDs.insert(chat.id)
		removeColumn(of: chat)
		save()
	}

	/// Takes a chat out of the side-by-side view. The chat stays open.
	func closeColumn(of chat: Chat) {
		guard columnIDs.count > 1 else { return }
		removeColumn(of: chat)
	}

	/// Makes a chat in the main window the one you're working in.
	func focus(on chat: Chat) {
		guard columnIDs.contains(chat.id) else { return }
		selectedChatID = chat.id
	}

	/// Whether you can start typing in a chat as soon as it appears. Next to other chats, only the selected one does.
	func takesFocus(_ chat: Chat) -> Bool {
		selectedChatID == chat.id || !columnIDs.contains(chat.id)
	}

	/// The chat in the window you're using.
	var frontChat: Chat? {
		chats.first { separateWindows[$0.id]?.window?.isKeyWindow == true } ?? selectedChat
	}

	private func removeColumn(of chat: Chat) {
		guard let index = columnIDs.firstIndex(of: chat.id) else { return }
		columnIDs.remove(at: index)
		if selectedChatID == chat.id {
			selectedChatID = columnIDs.isEmpty ? nil : columnIDs[min(index, columnIDs.count - 1)]
		}
		updateFrontChat()
	}

	/// Removes a chat from the app and stops watching its file. The file stays where it is.
	func close(_ chat: Chat) {
		guard chats.contains(where: { $0 === chat }) else { return }
		chat.stop()
		chats.removeAll { $0 === chat }
		// The chat's own window closes when it's no longer in here.
		separateChatIDs.remove(chat.id)
		separateWindows[chat.id] = nil
		removeColumn(of: chat)
		save()
		updateDockBadge()
		updateActivity()
	}

	/// Follows a chat's file at another location. If that file is open already, its chat is shown.
	func move(_ chat: Chat, to url: URL) {
		if chats.contains(where: { $0 !== chat && $0.url == url }) {
			if columnIDs.contains(chat.id) {
				// So that the other chat takes this one's column.
				selectedChatID = chat.id
			}
			open(url)
			close(chat)
		} else {
			chat.follow(url)
			save()
		}
	}

	func attach(_ window: NSWindow) {
		guard self.window !== window else { return }
		self.window = window
		updateFrontChat()
	}

	func attach(_ window: NSWindow, to chat: Chat) {
		guard separateChatIDs.contains(chat.id) else { return }
		separateWindows[chat.id] = WindowReference(window: window)
		updateFrontChat()
	}

	/// The window that has only this chat in it.
	func separateWindow(for url: URL) -> NSWindow? {
		chats.first { $0.url == url && separateChatIDs.contains($0.id) }.flatMap { separateWindows[$0.id]?.window }
	}

	@discardableResult
	private func follow(fileAt url: URL) -> Chat {
		if let chat = chats.first(where: { $0.url == url }) { return chat }
		let chat = Chat(url: url)
		chat.onUnreadCountChange = { [weak self] in self?.updateDockBadge() }
		chat.onWatchingChange = { [weak self] in
			self?.updateActivity()
			self?.updateDockBadge()
		}
		chat.onNewMessages = { [weak chat] messages in
			guard let chat, !NSApp.isActive else { return }
			ChatNotifications.shared.announce(messages, in: chat.url, chatName: chat.name)
		}
		chat.onRead = { [weak chat] messages in
			guard let chat else { return }
			ChatNotifications.shared.withdraw(messages, in: chat.url)
		}
		chats.append(chat)
		chat.start()
		AgentStatusMonitor.shared.applyReportedDetails(to: chat)
		updateActivity()
		ChatNotifications.shared.requestPermission()
		return chat
	}

	private func updateActivity() {
		let isWatchingAny = chats.contains { $0.isWatching }
		if isWatchingAny, activity == nil {
			activity = ProcessInfo.processInfo.beginActivity(
				options: .userInitiatedAllowingIdleSystemSleep,
				reason: "Watching chats for new messages"
			)
		} else if !isWatchingAny, let activity {
			ProcessInfo.processInfo.endActivity(activity)
			self.activity = nil
		}
	}

	private func save() {
		defaults.set(chats.map { $0.url.path(percentEncoded: false) }, forKey: Self.openPathsKey)
		ChatRegistryStore.shared.sync()
	}

	private func updateFrontChat() {
		func isUsed(_ window: NSWindow?) -> Bool {
			NSApp.isActive && (window?.isMainWindow == true || window?.isKeyWindow == true)
		}
		let isMainWindowUsed = isUsed(window)
		for chat in chats {
			let isInFront = columnIDs.contains(chat.id) ? isMainWindowUsed : isUsed(separateWindows[chat.id]?.window)
			if chat.isInFront != isInFront {
				chat.isInFront = isInFront
			}
		}
	}

	private func updateDockBadge() {
		let unreadCount = chats.reduce(0) { $0 + $1.badgeCount }
		NSApp.dockTile.badgeLabel = unreadCount > 0 ? String(unreadCount) : nil
	}

	/// A chat stays open when its own window closes. It's still in the sidebar.
	@objc private func windowWillClose(_ notification: Notification) {
		guard
			let closingWindow = notification.object as? NSWindow,
			let chatID = separateWindows.first(where: { $0.value.window === closingWindow })?.key
		else { return }
		separateWindows[chatID] = nil
		separateChatIDs.remove(chatID)
		updateFrontChat()
	}

	@objc private func windowFocusDidChange(_ notification: Notification) {
		updateFrontChat()
	}

	@objc private func applicationDidBecomeActive(_ notification: Notification) {
		updateFrontChat()
		for chat in chats {
			chat.refresh()
		}
	}

	@objc private func applicationWillTerminate(_ notification: Notification) {
		for chat in chats {
			chat.saveNow()
		}
	}
}
