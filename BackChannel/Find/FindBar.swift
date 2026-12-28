import SwiftUI

/// The bar above the messages that finds text in one chat.
struct FindBar: View {
	let chat: Chat
	@FocusState private var isFieldFocused: Bool

	private struct Request: Equatable {
		let query: String
		let messages: [ChatMessage]
	}

	private var status: String {
		let find = chat.find
		guard !find.matchedQuery.isBlank else { return "" }
		guard let currentID = find.currentID, let index = find.matchIDs.firstIndex(of: currentID) else { return "Not found" }
		return find.matchIDs.count == 1 ? "1 message" : "\(index + 1) of \(find.matchIDs.count) messages"
	}

	var body: some View {
		@Bindable var find = chat.find
		HStack(spacing: 8) {
			TextField("Find", text: $find.query, prompt: Text("Find in Chat"))
				.textFieldStyle(.roundedBorder)
				.focused($isFieldFocused)
				.onSubmit {
					find.move(by: 1)
					isFieldFocused = true
				}
			Text(status)
				.font(.callout)
				.monospacedDigit()
				.foregroundStyle(.secondary)
				.lineLimit(1)
				.fixedSize()
			ControlGroup {
				Button("Find Previous", systemImage: "chevron.up") {
					find.move(by: -1)
				}
				.help("Go to the previous message that matches")
				Button("Find Next", systemImage: "chevron.down") {
					find.move(by: 1)
				}
				.help("Go to the next message that matches")
			}
			.labelStyle(.iconOnly)
			.fixedSize()
			.disabled(find.matchIDs.isEmpty)
			Button("Done") {
				find.hide()
			}
			.keyboardShortcut(.cancelAction)
		}
		.padding(.horizontal, 12)
		.padding(.vertical, 8)
		.task(id: find.focusCount) {
			isFieldFocused = true
		}
		.task(id: Request(query: find.query, messages: chat.messages)) {
			await find.update(with: chat.messages)
		}
	}
}
