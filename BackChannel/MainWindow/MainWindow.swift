import AppKit
import SwiftUI

/// Your chats on the left, the one you're reading in the middle, and its collaborators in a sidebar on the right.
struct MainWindow: View {
	@Bindable private var windows = AppWindows.shared
	private let openChats = OpenChats.shared
	@State private var draft = NewChatDraft()
	@Environment(\.openWindow) private var openWindow

	var body: some View {
		NavigationSplitView {
			ChatSidebar()
				.navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 360)
		} detail: {
			detail
				.frame(minWidth: 460, minHeight: 420)
				.environment(\.collaboratorsVisibility, $windows.isShowingCollaborators)
				.focusedSceneValue(\.collaboratorsVisibility, openChats.selectedChat == nil ? nil : $windows.isShowingCollaborators)
				.inspector(isPresented: isInspectorShown) {
					CollaboratorsSidebar(chat: openChats.selectedChat)
						.inspectorColumnWidth(min: 240, ideal: 300, max: 440)
				}
				.toolbar {
					// With several chats, each has its own title and buttons, so that it's clear which chat they post in.
					if let chat = onlyShownChat {
						ChatTitleToolbarItems(chat: chat)
					}
					if let chat = onlyShownChat {
						ToolbarItemGroup(placement: .primaryAction) {
							ChatFollowControls(chat: chat)
						}
					}
					if openChats.selectedChat != nil {
						ToolbarItem(placement: .primaryAction) {
							CollaboratorsToggle(isOn: $windows.isShowingCollaborators)
						}
					}
					if let chat = onlyShownChat {
						ToolbarItemGroup(placement: .primaryAction) {
							ChatActions(chat: chat)
								.id(chat.id)
						}
					}
				}
		}
		.sheet(isPresented: $windows.isShowingNewChat) {
			NewChatView(draft: draft) {
				draft = NewChatDraft()
			}
		}
		.background(WindowAttachment { OpenChats.shared.attach($0) })
		.onAppear {
			windows.connect(openWindow: openWindow)
		}
	}

	/// The home screen has no collaborators, so the sidebar waits until a chat is back.
	private var isInspectorShown: Binding<Bool> {
		Binding {
			windows.isShowingCollaborators && openChats.selectedChat != nil
		} set: { isShown in
			if openChats.selectedChat != nil {
				windows.isShowingCollaborators = isShown
			}
		}
	}

	/// The chat in the window when there's only one next to the sidebar.
	private var onlyShownChat: Chat? {
		openChats.columnIDs.count == 1 ? openChats.selectedChat : nil
	}

	@ViewBuilder
	private var detail: some View {
		if let selectedChat = openChats.selectedChat {
			let columns = openChats.columns
			HStack(spacing: 0) {
				ForEach(columns) { chat in
					if chat.id != columns.first?.id {
						Divider()
					}
					ChatColumn(chat: chat, isSelected: chat.id == selectedChat.id, isAlone: columns.count == 1)
						.frame(minWidth: columns.count == 1 ? 460 : 320, maxWidth: .infinity)
				}
			}
			.navigationTitle(selectedChat.url.deletingLastPathComponent().lastPathComponent)
			.navigationSubtitle(selectedChat.url.lastPathComponent)
			.toolbar(removing: onlyShownChat == nil ? nil : .title)
		} else {
			HomeView()
		}
	}
}

/// Hands over the window that a view is in.
struct WindowAttachment: NSViewRepresentable {
	let onAttach: (NSWindow) -> Void

	func makeNSView(context: Context) -> AttachmentView {
		AttachmentView(onAttach: onAttach)
	}

	func updateNSView(_ view: AttachmentView, context: Context) {}

	final class AttachmentView: NSView {
		private let onAttach: (NSWindow) -> Void

		init(onAttach: @escaping (NSWindow) -> Void) {
			self.onAttach = onAttach
			super.init(frame: .zero)
		}

		@available(*, unavailable)
		required init?(coder: NSCoder) {
			fatalError("Not used")
		}

		override func viewDidMoveToWindow() {
			super.viewDidMoveToWindow()
			// Not during a view update, because this changes what the chat shows.
			Task { [weak self] in
				guard let self, let window else { return }
				onAttach(window)
			}
		}
	}
}
