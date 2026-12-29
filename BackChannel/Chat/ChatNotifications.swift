import Foundation
import UserNotifications

/// Tells you about new messages while you're in another app.
final class ChatNotifications {
	static let shared = ChatNotifications()

	nonisolated private static let pathKey = "chatPath"
	private let responder = Responder()
	private var hasRequestedPermission = false

	/// Must run before the app finishes launching, so that a click that launches the app is delivered.
	func activate() {
		UNUserNotificationCenter.current().delegate = responder
	}

	func requestPermission() {
		guard !hasRequestedPermission else { return }
		hasRequestedPermission = true
		Task {
			_ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
		}
	}

	func announce(_ messages: [ChatMessage], in chat: URL, chatName: String? = nil) {
		let folder = chat.deletingLastPathComponent().lastPathComponent
		let subtitle = chatName.map { "\($0) in \(folder)" } ?? "\(chat.lastPathComponent) in \(folder)"
		for message in messages {
			let content = UNMutableNotificationContent()
			content.title = message.sender
			content.subtitle = subtitle
			content.body = message.previewText ?? "New message"
			content.sound = .default
			content.threadIdentifier = chat.path(percentEncoded: false)
			content.userInfo = [Self.pathKey: chat.path(percentEncoded: false)]
			let request = UNNotificationRequest(
				identifier: Self.identifier(of: message, in: chat), content: content, trigger: nil
			)
			UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
		}
	}

	/// Removes notifications for messages you've now seen.
	func withdraw(_ messages: [ChatMessage], in chat: URL) {
		UNUserNotificationCenter.current().removeDeliveredNotifications(
			withIdentifiers: messages.map { Self.identifier(of: $0, in: chat) }
		)
	}

	private static func identifier(of message: ChatMessage, in chat: URL) -> String {
		"\(chat.path(percentEncoded: false))#\(message.id)"
	}

	/// The system may call this on any thread.
	nonisolated private final class Responder: NSObject, UNUserNotificationCenterDelegate {
		func userNotificationCenter(
			_ center: UNUserNotificationCenter,
			didReceive response: UNNotificationResponse,
			withCompletionHandler completionHandler: @escaping () -> Void
		) {
			if let path = response.notification.request.content.userInfo[ChatNotifications.pathKey] as? String {
				Task { @MainActor in
					AppWindows.shared.openChat(at: URL(filePath: path))
				}
			}
			completionHandler()
		}
	}
}
