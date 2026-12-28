import Foundation
import SwiftUI

extension EnvironmentValues {
	/// The folder the open chat is in, where code references are looked up.
	@Entry var chatFolder = URL(filePath: "/")
	/// Whether this window shows its Collaborators sidebar.
	@Entry var collaboratorsVisibility: Binding<Bool>?
}

extension FocusedValues {
	/// The same for the window you're using, for the menu bar. It's `nil` when that window has no chat.
	@Entry var collaboratorsVisibility: Binding<Bool>?
}

/// A chat in the window, on its own or next to others.
struct ChatColumn: View {
	@Bindable var chat: Chat
	let isSelected: Bool
	let isAlone: Bool

	var body: some View {
		VStack(spacing: 0) {
			if !isAlone {
				header
				Divider()
			}
			if chat.find.isShown {
				FindBar(chat: chat)
				Divider()
			}
			MessageList(chat: chat)
		}
		.overlay(alignment: .top) {
			if isAlone {
				ToolbarBackdrop()
			}
		}
		.sheet(isPresented: $chat.isEditingBrief) {
			BriefEditor(chat: chat)
		}
		.environment(chat)
		.environment(\.chatFolder, chat.url.deletingLastPathComponent())
		.simultaneousGesture(TapGesture().onEnded(select))
	}

	/// A narrow pane has no room for the follow buttons. They're in the "…" menu too.
	@ViewBuilder
	private var header: some View {
		ViewThatFits(in: .horizontal) {
			headerContent(showsFollowControls: true)
			headerContent(showsFollowControls: false)
		}
		.background(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
		.contentShape(.rect)
	}

	@ViewBuilder
	private func headerContent(showsFollowControls: Bool) -> some View {
		HStack(spacing: 8) {
			ChatTitle(chat: chat)
			Spacer(minLength: 4)
			if showsFollowControls {
				ChatFollowControls(chat: chat)
					.controlSize(.small)
					.fixedSize()
			}
			ChatActions(chat: chat)
				.controlSize(.small)
				.fixedSize()
			IconButton(title: "Close Pane", systemImage: "xmark", help: "Close this pane and keep the chat open") {
				OpenChats.shared.closeColumn(of: chat)
			}
		}
		.padding(.leading, 16)
		.padding(.trailing, 10)
		.padding(.vertical, 8)
	}

	private func select() {
		guard !isSelected else { return }
		// Does nothing after a click on Close Pane, which is inside this view too.
		OpenChats.shared.focus(on: chat)
	}
}

/// The buttons that post a ready-made message.
struct ChatActions: View {
	let chat: Chat
	@State private var isConfirmingEnd = false

	var body: some View {
		Button("Approve") {
			Task { await chat.approve() }
		}
		.help("Post that you approve the plan")
		.disabled(!chat.canPost || chat.lastAgentMessage == nil)

		Button("End Discussion") {
			isConfirmingEnd = true
		}
		.help("Tell the agents that they can stop waiting")
		.disabled(!chat.canPost)
		.confirmationDialog("End this discussion?", isPresented: $isConfirmingEnd) {
			Button("End Discussion", role: .destructive) {
				Task { await chat.endDiscussion() }
			}
		} message: {
			Text("A message in the chat will tell the agents that they can stop waiting.")
		}
	}
}

/// The project folder and the file name, followed by the menu for the chat's file.
struct ChatTitle: View {
	let chat: Chat
	@State private var isConfirmingDelete = false

	var body: some View {
		HStack(spacing: 8) {
			VStack(alignment: .leading, spacing: 1) {
				Text(chat.url.deletingLastPathComponent().lastPathComponent)
					.fontWeight(.semibold)
				Text(chat.url.lastPathComponent)
					.font(.caption)
					.foregroundStyle(.secondary)
					.truncationMode(.middle)
			}
			.lineLimit(1)
			.help(chat.url.abbreviatedPath)

			EllipsisMenu(help: "Watch, share, export or delete this chat") {
				Button("Edit Issue and Rules…") {
					chat.isEditingBrief = true
				}
				.disabled(!chat.canPost)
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
			.deleteChatConfirmation(isPresented: $isConfirmingDelete, for: chat.url)
		}
	}
}

/// The title of a window that shows one chat. It replaces the standard title, which can't have a menu next to it.
struct ChatTitleToolbarItems: ToolbarContent {
	let chat: Chat

	var body: some ToolbarContent {
		ToolbarItem(placement: .navigation) {
			ChatTitle(chat: chat)
				.id(chat.id)
				.padding(.leading, 14)
				.padding(.trailing, 6)
		}
		.sharedBackgroundVisibility(.hidden)
		// The standard title also keeps the buttons at the other end of the toolbar. Without it, this has to.
		ToolbarSpacer(.flexible, placement: .primaryAction)
	}
}

/// Blurs the messages that scroll behind the toolbar. The system does that only behind its own title.
private struct ToolbarBackdrop: View {
	var body: some View {
		Color.clear
			.frame(height: 0)
			.background(.bar, ignoresSafeAreaEdges: .top)
			.allowsHitTesting(false)
			.accessibilityHidden(true)
	}
}
