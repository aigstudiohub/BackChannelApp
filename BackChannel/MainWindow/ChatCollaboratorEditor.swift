import SwiftUI

/// Adds a collaborator to a chat that exists already, or changes one.
struct ChatCollaboratorEditor: View {
	let chat: Chat
	/// The collaborator as it is in the chat, or `nil` to add one.
	let original: Collaborator?
	@State private var entry: Collaborator
	@State private var error: String?
	@State private var isConfirmingRemoval = false
	@Environment(\.dismiss) private var dismiss

	init(chat: Chat, original: Collaborator?, entry: Collaborator) {
		self.chat = chat
		self.original = original
		_entry = State(initialValue: entry)
	}

	/// Why the entry can't be saved, or `nil` when it can.
	private var problem: String? {
		guard !entry.name.isBlank else { return nil }
		if let problem = UserIdentity.problem(withName: entry.name) {
			return problem
		}
		if chat.resolved(entry, replacing: original) == nil {
			return "“\(entry.trimmedName)” is already used in this chat. Enter a different name, model or effort."
		}
		return nil
	}

	private var willPost: Bool {
		guard !entry.name.isBlank, let collaborator = chat.resolved(entry, replacing: original) else { return false }
		return chat.announcement(of: collaborator, replacing: original) != nil
	}

	private var canSave: Bool {
		guard !entry.name.isBlank, problem == nil, entry != original, !chat.isPosting else { return false }
		return !willPost || chat.canPost
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 16) {
			Text(original == nil ? "Add Collaborator" : "Edit Collaborator")
				.font(.title3.weight(.semibold))
			CollaboratorFields(collaborator: $entry)
			if let problem = problem ?? error {
				Text(problem)
					.font(.callout)
					.foregroundStyle(.red)
					.fixedSize(horizontal: false, vertical: true)
			} else if willPost {
				Text("A message in the chat tells the agents about this change.")
					.font(.callout)
					.foregroundStyle(.secondary)
					.fixedSize(horizontal: false, vertical: true)
			}
			HStack {
				if let original {
					Button("Remove…", role: .destructive) {
						isConfirmingRemoval = true
					}
					.disabled(!chat.canPost)
					.removalConfirmation(for: original, isPresented: $isConfirmingRemoval) {
						remove(original)
					}
				}
				Spacer()
				Button("Cancel", role: .cancel) {
					dismiss()
				}
				.keyboardShortcut(.cancelAction)
				Button(original == nil ? "Add" : "Save", action: save)
					.keyboardShortcut(.defaultAction)
					.disabled(!canSave)
			}
		}
		.padding(20)
		.frame(width: 380)
	}

	private func save() {
		error = nil
		Task {
			if await chat.save(entry, replacing: original) {
				dismiss()
			} else {
				error = chat.composerError
			}
		}
	}

	private func remove(_ collaborator: Collaborator) {
		error = nil
		Task {
			if await chat.remove(collaborator) {
				dismiss()
			} else {
				error = chat.composerError
			}
		}
	}
}

extension View {
	/// Asks before a collaborator is removed from a chat. Goes on the view that has the Remove command.
	@ViewBuilder
	func removalConfirmation(
		for collaborator: Collaborator, isPresented: Binding<Bool>, onRemove: @escaping () -> Void
	) -> some View {
		confirmationDialog("Remove \(collaborator.chatName) from this chat?", isPresented: isPresented) {
			Button("Remove", role: .destructive, action: onRemove)
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("A message in the chat tells the agents that \(collaborator.chatName) is no longer part of the discussion. Earlier messages from \(collaborator.chatName) stay in the chat.")
		}
	}
}
