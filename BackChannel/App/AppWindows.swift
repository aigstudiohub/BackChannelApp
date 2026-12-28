import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// What the app's windows show. Places that aren't views, such as a notification, open chats through it too.
@Observable
final class AppWindows {
	static let shared = AppWindows()
	static let mainWindowID = "main"
	static let chatWindowID = "chat"

	var isShowingNewChat = false
	var isShowingCollaborators = false {
		didSet { defaults.set(isShowingCollaborators, forKey: Self.collaboratorsKey) }
	}

	@ObservationIgnored private let defaults: UserDefaults
	@ObservationIgnored private var openWindow: OpenWindowAction?
	private static let collaboratorsKey = "isShowingCollaborators"

	init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		isShowingCollaborators = defaults.bool(forKey: Self.collaboratorsKey)
	}

	func connect(openWindow: OpenWindowAction) {
		self.openWindow = openWindow
	}

	/// Shows a chat in the main window, or brings its own window forward when it has one.
	func openChat(at url: URL) {
		let url = url.canonicalFileURL
		if let window = OpenChats.shared.separateWindow(for: url) {
			bringForward(window)
		} else {
			OpenChats.shared.open(url)
			showMainWindow()
		}
	}

	/// Goes to the chat before or after the current one, in the order of the sidebar.
	func openNeighbor(offset: Int) {
		let chats = ChatActivity.shared.sorted(OpenChats.shared.chats, by: \.url)
		guard !chats.isEmpty else { return }
		guard let index = chats.firstIndex(where: { $0 === OpenChats.shared.frontChat }) else {
			openChat(at: chats[0].url)
			return
		}
		openChat(at: chats[(index + offset + chats.count) % chats.count].url)
	}

	func openChatInNewWindow(at url: URL) {
		let url = url.canonicalFileURL
		if let window = OpenChats.shared.separateWindow(for: url) {
			bringForward(window)
		} else if let openWindow {
			OpenChats.shared.openSeparately(url)
			NSApp.activate()
			openWindow(id: Self.chatWindowID, value: url)
		}
	}

	private func bringForward(_ window: NSWindow) {
		NSApp.activate()
		if window.isMiniaturized {
			window.deminiaturize(nil)
		}
		window.makeKeyAndOrderFront(nil)
	}

	func openChatInNewPane(at url: URL) {
		OpenChats.shared.openToSide(url.canonicalFileURL)
		showMainWindow()
	}

	/// Before the window has appeared for the first time, there's nothing to do: it appears by itself at launch.
	func showMainWindow() {
		NSApp.activate()
		if let window = OpenChats.shared.window, window.isMiniaturized {
			window.deminiaturize(nil)
		}
		openWindow?.callAsFunction(id: Self.mainWindowID)
	}

	func showNewChat() {
		isShowingNewChat = true
		showMainWindow()
	}

	func chooseChat() {
		if let url = Self.chooseChatFile() {
			openChat(at: url)
		}
	}

	/// Asks for a Markdown or text file.
	static func chooseChatFile(startingAt folder: URL? = nil) -> URL? {
		let panel = NSOpenPanel()
		panel.canChooseDirectories = false
		panel.allowsMultipleSelection = false
		panel.allowedContentTypes = [UTType(filenameExtension: "md"), .text].compactMap(\.self)
		panel.directoryURL = folder
		return panel.runModal() == .OK ? panel.url?.canonicalFileURL : nil
	}
}
