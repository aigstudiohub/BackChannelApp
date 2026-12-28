import SwiftUI

/// The buttons that decide how a chat keeps up with its file. Each is highlighted while it's on.
struct ChatFollowControls: View {
	@Bindable var chat: Chat

	private var isWatching: Binding<Bool> {
		Binding {
			chat.isWatching
		} set: { newValue in
			chat.setWatching(newValue)
		}
	}

	var body: some View {
		Toggle(isOn: isWatching) {
			Label("Watch", systemImage: chat.isWatching ? "eye.fill" : "eye.slash")
		}
		.toggleStyle(.button)
		.labelStyle(.iconOnly)
		.help(chat.isWatching ? "Stop watching this chat for new messages" : "Watch this chat for new messages")

		Toggle(isOn: $chat.scrollsToNewMessages) {
			Label("Scroll to New Messages", systemImage: "text.line.last.and.arrowtriangle.forward")
		}
		.toggleStyle(.button)
		.labelStyle(.iconOnly)
		.help(chat.scrollsToNewMessages ? "Stop scrolling to new messages" : "Scroll to new messages")
	}
}

/// The same choices as menu commands.
struct ChatFollowCommands: View {
	@Bindable var chat: Chat

	var body: some View {
		Button(chat.isWatching ? "Stop Watching" : "Watch") {
			chat.setWatching(!chat.isWatching)
		}
		Toggle("Scroll to New Messages", isOn: $chat.scrollsToNewMessages)
	}
}
