import AppKit
import SwiftUI

/// A window with one chat. You get one by choosing Open in New Window.
struct ChatWindow: View {
	@Binding var url: URL?
	@State private var chat: Chat?
	@State private var isShowingCollaborators = false
	@Environment(\.dismiss) private var dismiss
	private let openChats = OpenChats.shared

	/// Turns false when the chat is closed or moves to the main window.
	private var isStillHere: Bool {
		chat.map { openChats.separateChatIDs.contains($0.id) } ?? true
	}

	var body: some View {
		Group {
			if let chat {
				content(for: chat)
			} else {
				Color.clear
			}
		}
		.frame(minWidth: 460, minHeight: 420)
		.onAppear(perform: findChat)
		.onChange(of: url) { findChat() }
		.onChange(of: isStillHere) {
			if !isStillHere {
				dismiss()
			}
		}
		.onChange(of: chat?.url) { _, newURL in
			// Keeps the window with its chat when the file is opened from a new location.
			if let newURL, newURL != url {
				url = newURL
			}
		}
	}

	@ViewBuilder
	private func content(for chat: Chat) -> some View {
		ChatColumn(chat: chat, isSelected: true, isAlone: true)
			.navigationTitle(chat.url.deletingLastPathComponent().lastPathComponent)
			.navigationSubtitle(chat.url.lastPathComponent)
			.toolbar(removing: .title)
			.environment(\.collaboratorsVisibility, $isShowingCollaborators)
			.focusedSceneValue(\.collaboratorsVisibility, $isShowingCollaborators)
			.inspector(isPresented: $isShowingCollaborators) {
				CollaboratorsSidebar(chat: chat)
					.inspectorColumnWidth(min: 240, ideal: 300, max: 440)
			}
			.toolbar {
				ChatTitleToolbarItems(chat: chat)
				ToolbarItemGroup(placement: .primaryAction) {
					ChatFollowControls(chat: chat)
				}
				ToolbarItemGroup(placement: .primaryAction) {
					ChatActions(chat: chat)
					CollaboratorsToggle(isOn: $isShowingCollaborators)
				}
			}
			.background(WindowAttachment { window in
				// Keeps the window from becoming a tab of another one.
				window.tabbingMode = .disallowed
				openChats.attach(window, to: chat)
			})
	}

	private func findChat() {
		guard let url, chat?.url != url else { return }
		chat = openChats.chats.first { $0.url == url && openChats.separateChatIDs.contains($0.id) }
		if chat == nil {
			dismiss()
		}
	}
}
