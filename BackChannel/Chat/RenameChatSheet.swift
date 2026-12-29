import Foundation
import SwiftUI

extension View {
	/// Shows the dialog to rename a chat by updating its `# Heading` in the file.
	func renameChatSheet(isPresented: Binding<Bool>, for chat: Chat) -> some View {
		sheet(isPresented: isPresented) {
			RenameChatView(chat: chat)
		}
	}
}

private struct RenameChatView: View {
	let chat: Chat
	@State private var name: String
	@State private var error: String?
	@State private var isSaving = false
	@FocusState private var isFieldFocused: Bool
	@Environment(\.dismiss) private var dismiss

	init(chat: Chat) {
		self.chat = chat
		_name = State(initialValue: chat.name ?? "")
	}

	private var normalizedInput: String? {
		ChatFileTitle.customName(from: name)
	}

	private var isUnchanged: Bool {
		normalizedInput == chat.name
	}

	private var canSave: Bool {
		!isSaving && !chat.isPosting && !chat.hasConnectedAgents && !isUnchanged
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text("Rename Chat")
				.font(.headline)

			Text("Updates the # heading at the top of \(chat.url.lastPathComponent). Leave blank to show the project folder name.")
				.font(.callout)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)

			TextField("Chat name", text: $name, prompt: Text(chat.folderName))
				.textFieldStyle(.roundedBorder)
				.focused($isFieldFocused)
				.disabled(isSaving)
				.onSubmit(save)

			if chat.hasConnectedAgents {
				Label(
					"Disconnect agents before renaming so their position in the chat stays valid.",
					systemImage: "exclamationmark.triangle.fill"
				)
				.font(.callout)
				.foregroundStyle(.secondary)
				.fixedSize(horizontal: false, vertical: true)
			}

			if let error {
				Text(error)
					.font(.callout)
					.foregroundStyle(.red)
					.fixedSize(horizontal: false, vertical: true)
			}

			HStack {
				Spacer()
				Button("Cancel", role: .cancel) {
					dismiss()
				}
				.keyboardShortcut(.cancelAction)
				Button("Save", action: save)
					.keyboardShortcut(.defaultAction)
					.disabled(!canSave)
			}
		}
		.padding(20)
		.frame(width: 420)
		.onAppear {
			isFieldFocused = true
		}
	}

	private func save() {
		guard canSave else { return }
		error = nil
		isSaving = true
		Task {
			do {
				try await chat.rename(to: name)
				dismiss()
			} catch {
				self.error = error.localizedDescription
				isSaving = false
			}
		}
	}
}
