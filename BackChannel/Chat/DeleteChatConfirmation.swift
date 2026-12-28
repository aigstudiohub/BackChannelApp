import Foundation
import SwiftUI

extension View {
	/// Asks before a chat's file goes to the Trash. Attach it to the row, card or menu that has the Delete Chat command.
	@ViewBuilder
	func deleteChatConfirmation(isPresented: Binding<Bool>, for url: URL) -> some View {
		modifier(DeleteChatConfirmation(isPresented: isPresented, url: url))
	}
}

private struct DeleteChatConfirmation: ViewModifier {
	@Binding var isPresented: Bool
	let url: URL

	private var explanation: String {
		var items = "The file moves to the Trash."
		// Looked up only when the dialog is open, because it reads the folder.
		if isPresented, let imagesFolder = ImageStore.ownFolder(of: url) {
			items = "The file and its images folder, “\(imagesFolder.lastPathComponent)”, move to the Trash."
		}
		return "\(items) Agents can no longer post in this chat."
	}

	func body(content: Content) -> some View {
		content
			.confirmationDialog("Delete “\(url.lastPathComponent)”?", isPresented: $isPresented, titleVisibility: .visible) {
				Button("Move to Trash", role: .destructive) {
					ChatFileActions.moveToTrash(url)
				}
			} message: {
				Text(explanation)
			}
	}
}
