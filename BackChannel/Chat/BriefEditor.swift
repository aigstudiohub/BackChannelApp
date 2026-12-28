import SwiftUI

/// Changes the issue and the project rules of a chat that exists already.
struct BriefEditor: View {
	let chat: Chat
	@State private var brief: ChatBrief
	@State private var error: String?
	@Environment(\.dismiss) private var dismiss

	init(chat: Chat) {
		self.chat = chat
		_brief = State(initialValue: chat.brief)
	}

	var body: some View {
		VStack(spacing: 0) {
			Form {
				Section {
					MultilineField(title: "Issue", text: $brief.issue, height: 190)
				} header: {
					VStack(alignment: .leading, spacing: 4) {
						Text("Issue and Project Rules")
							.font(.title2.weight(.semibold))
							.foregroundStyle(.primary)
						Text("Your changes are posted as a message, so agents already in the chat see them.")
							.font(.callout)
							.foregroundStyle(.secondary)
					}
					.padding(.bottom, 6)
				}
				Section {
					MultilineField(title: "Project rules", text: $brief.projectRules, height: 130)
				}
			}
			.formStyle(.grouped)

			Divider()
			HStack {
				if let error {
					Text(error)
						.font(.callout)
						.foregroundStyle(.red)
						.fixedSize(horizontal: false, vertical: true)
				}
				Spacer()
				Button("Cancel", role: .cancel) {
					dismiss()
				}
				.keyboardShortcut(.cancelAction)
				Button("Post Changes", action: save)
					.keyboardShortcut(.defaultAction)
					.disabled(chat.brief.updateMessage(to: brief) == nil || !chat.canPost)
			}
			.padding(16)
		}
		.frame(width: 580, height: 560)
	}

	private func save() {
		error = nil
		Task {
			if await chat.update(brief) {
				dismiss()
			} else {
				error = chat.composerError
			}
		}
	}
}
