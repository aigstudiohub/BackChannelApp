import Foundation
import SwiftUI

/// What happened to the file, shown at the top of the chat.
struct ChatNotices: View {
	let chat: Chat

	private var isEmpty: Bool {
		chat.isWatching && chat.notice == nil && chat.vanishedMessages.isEmpty
	}

	var body: some View {
		VStack(spacing: 8) {
			if !chat.isWatching {
				NoticeBar(
					message: "You’ve stopped watching this chat. New messages don’t appear here.",
					systemImage: "eye.slash.fill",
					color: .secondary
				) {
					Button("Watch") {
						chat.setWatching(true)
					}
				}
			}
			if let notice = chat.notice {
				NoticeBar(message: notice.message) {
					actions(for: notice)
				}
			}
			ForEach(chat.vanishedMessages) { message in
				NoticeBar(message: "Your message from \(message.time) is no longer in the file.") {
					Button("Post Again") {
						Task { await chat.postAgain(message) }
					}
					.disabled(!chat.canPost)
					Button("Dismiss") {
						chat.dismissVanished(message)
					}
				}
				.help(chat.dateSent(message).map { MessageDate.fullLabel(for: $0) } ?? message.time)
			}
		}
		.padding(.vertical, isEmpty ? 0 : 8)
	}

	@ViewBuilder
	private func actions(for notice: ChatNotice) -> some View {
		switch notice {
			case .moved(let newURL):
				Button("Open There") {
					OpenChats.shared.move(chat, to: newURL)
				}
			case .deleted, .notFound:
				Button("Locate…") {
					if let url = AppWindows.chooseChatFile(startingAt: chat.url.deletingLastPathComponent()) {
						OpenChats.shared.move(chat, to: url)
					}
				}
			case .shortened:
				Button("Dismiss") {
					chat.dismissNotice()
				}
			case .unreadable, .emptied:
				EmptyView()
		}
	}
}

private struct NoticeBar<Actions: View>: View {
	let message: String
	var systemImage = "exclamationmark.triangle.fill"
	var color = Color.yellow
	@ViewBuilder let actions: Actions

	var body: some View {
		HStack(spacing: 10) {
			Image(systemName: systemImage)
				.foregroundStyle(color)
				.accessibilityHidden(true)
			Text(message)
				.fixedSize(horizontal: false, vertical: true)
			Spacer(minLength: 12)
			actions
		}
		.padding(.horizontal, 14)
		.padding(.vertical, 9)
		.background(.regularMaterial, in: .rect(cornerRadius: 12))
		.overlay {
			RoundedRectangle(cornerRadius: 12).strokeBorder(.separator)
		}
	}
}
