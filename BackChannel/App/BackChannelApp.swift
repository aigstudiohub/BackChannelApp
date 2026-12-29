import AppKit
import SwiftUI

@main
struct BackChannelApp: App {
	@NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

	var body: some Scene {
		// The window for every chat. Not a DocumentGroup: a document app saves a file by rewriting it, and nothing here
		// may do that.
		Window("Backchannel", id: AppWindows.mainWindowID) {
			MainWindow()
		}
		.defaultSize(width: 1080, height: 760)
		.defaultLaunchBehavior(.presented)
		.commands {
			ChatCommands()
			SidebarCommands()
		}

		// Appears only when you choose Open in New Window.
		WindowGroup(id: AppWindows.chatWindowID, for: URL.self) { $url in
			ChatWindow(url: $url)
		}
		.defaultSize(width: 720, height: 760)
		.defaultLaunchBehavior(.suppressed)
		.restorationBehavior(.disabled)

		Settings {
			SettingsView()
		}
	}
}

final class AppDelegate: NSObject, NSApplicationDelegate {
	func applicationWillFinishLaunching(_ notification: Notification) {
		ChatNotifications.shared.activate()
		OpenChats.shared.restore()
		ChatRegistryStore.shared.sync()
		_ = try? HelperInstaller.installOrUpdateIfNeeded()
		AgentStatusMonitor.shared.start()
		SidebarEdgeGuard.shared.start()
	}

	/// The open chats are still followed while the window is closed.
	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
		false
	}

	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
		guard !hasVisibleWindows else { return true }
		AppWindows.shared.showMainWindow()
		return false
	}
}

private struct ChatCommands: Commands {
	private let openChats = OpenChats.shared
	private let windows = AppWindows.shared
	@FocusedBinding(\.collaboratorsVisibility) private var isShowingCollaborators: Bool?

	/// The chat in the window you're using. Unlike `frontChat`, this updates the menu when you switch windows.
	private var menuChat: Chat? {
		let separateChat = openChats.chats.first { openChats.separateChatIDs.contains($0.id) && $0.isInFront }
		return separateChat ?? openChats.selectedChat
	}

	var body: some Commands {
		CommandGroup(replacing: .newItem) {
			Button("New Chat…") {
				windows.showNewChat()
			}
			.keyboardShortcut("n")

			Button("Open…") {
				windows.chooseChat()
			}
			.keyboardShortcut("o")

			Divider()

			if let chat = menuChat {
				Button("Rename Chat…") {
					chat.isRenaming = true
				}
				.disabled(!chat.canOpenRename)
				Button("Edit Issue and Rules…") {
					chat.isEditingBrief = true
				}
				.disabled(!chat.canPost)
				ChatFollowCommands(chat: chat)
				Divider()
			}

			Button("Close Chat") {
				if let chat = openChats.frontChat {
					openChats.close(chat)
				}
			}
			.keyboardShortcut("w", modifiers: [.command, .shift])
			.disabled(openChats.selectedChat == nil && openChats.separateChatIDs.isEmpty)

			Divider()

			fileButton("Export a Copy…", action: ChatFileActions.exportCopy)
				.keyboardShortcut("s", modifiers: [.command, .shift])
			Button("Export Conversation (.jsonl)…") {
				if let chat = openChats.frontChat, !chat.messages.isEmpty {
					ChatFileActions.exportConversation(chat)
				}
			}
			.disabled(openChats.chats.allSatisfy(\.messages.isEmpty))
			fileButton("Show in Finder") { ChatFileActions.showInFinder($0.url) }
				.keyboardShortcut("r", modifiers: [.command, .shift])
			fileButton("Open in Default App") { ChatFileActions.openInDefaultApp($0.url) }
		}

		CommandGroup(after: .pasteboard) {
			Divider()
			fileButton("Copy Discussion", action: ChatFileActions.copyDiscussion)
				.keyboardShortcut("c", modifiers: [.command, .shift])
			fileButton("Copy File Path") { ChatFileActions.copyPath(of: $0.url) }
				.keyboardShortcut("c", modifiers: [.command, .option])
		}

		CommandGroup(replacing: .textEditing) {
			Menu("Find") {
				findButton("Find…") { $0.show() }
					.keyboardShortcut("f")
				findButton("Find Next") { $0.move(by: 1) }
					.keyboardShortcut("g")
				findButton("Find Previous") { $0.move(by: -1) }
					.keyboardShortcut("g", modifiers: [.command, .shift])
			}
		}

		CommandGroup(after: .sidebar) {
			Button("Home") {
				openChats.showHome()
				windows.showMainWindow()
			}
			.keyboardShortcut("h", modifiers: [.command, .shift])

			Button(isShowingCollaborators == true ? "Hide Collaborators" : "Show Collaborators") {
				isShowingCollaborators?.toggle()
			}
			.keyboardShortcut("i", modifiers: [.command, .option])
			.disabled(isShowingCollaborators == nil)
		}

		CommandGroup(before: .windowList) {
			Button("Show Previous Chat") {
				windows.openNeighbor(offset: -1)
			}
			.keyboardShortcut("[", modifiers: [.command, .shift])
			.disabled(openChats.chats.count < 2)

			Button("Show Next Chat") {
				windows.openNeighbor(offset: 1)
			}
			.keyboardShortcut("]", modifiers: [.command, .shift])
			.disabled(openChats.chats.count < 2)

			Divider()
		}
	}

	@ViewBuilder
	private func findButton(_ title: LocalizedStringKey, action: @escaping (ChatFind) -> Void) -> some View {
		Button(title) {
			if let chat = openChats.frontChat {
				action(chat.find)
			}
		}
		.disabled(openChats.chats.isEmpty)
	}

	/// A command for the chat in the window you're using.
	@ViewBuilder
	private func fileButton(_ title: LocalizedStringKey, action: @escaping (Chat) -> Void) -> some View {
		Button(title) {
			if let chat = openChats.frontChat {
				action(chat)
			}
		}
		.disabled(openChats.chats.isEmpty)
	}
}
