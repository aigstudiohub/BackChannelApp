import SwiftUI

extension EnvironmentValues {
	/// The message whose questions you can answer, or `nil` where a question is only shown.
	@Entry var questionMessageID: Int?
}

/// A question from an agent, with options to choose from and room for an answer in your own words.
struct QuestionCard: View {
	let question: ChatQuestion
	@State private var chosenOptions: Set<String> = []
	@State private var comment = ""
	@State private var isChangingAnswer = false
	@Environment(Chat.self) private var chat: Chat?
	@Environment(\.questionMessageID) private var messageID
	@Environment(\.findHighlight) private var findHighlight

	private var canSend: Bool {
		chat?.canPost == true && !(chosenOptions.isEmpty && comment.isBlank)
	}

	var body: some View {
		let answer = messageID.flatMap { chat?.answer(to: question, askedIn: $0) }
		VStack(alignment: .leading, spacing: 12) {
			Text(Self.styled(question.text).marking(findHighlight))
				.fontWeight(.semibold)
				.textSelection(.enabled)
				.fixedSize(horizontal: false, vertical: true)

			if let answer, !isChangingAnswer {
				answered(with: answer)
			} else if messageID != nil, chat != nil {
				form(isAnswered: answer != nil)
			} else {
				ForEach(question.options, id: \.self) { option in
					optionLabel(option, isChosen: false)
				}
			}
		}
		.padding(14)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(.blue.opacity(0.07), in: .rect(cornerRadius: 12))
		.overlay {
			RoundedRectangle(cornerRadius: 12).strokeBorder(.blue.opacity(0.35))
		}
	}

	@ViewBuilder
	private func form(isAnswered: Bool) -> some View {
		if question.allowsSeveral, !question.options.isEmpty {
			Text("Choose one or more.")
				.font(.callout)
				.foregroundStyle(.secondary)
		}
		ForEach(question.options, id: \.self) { option in
			let isChosen = chosenOptions.contains(option)
			Button {
				choose(option)
			} label: {
				optionLabel(option, isChosen: isChosen)
			}
			.buttonStyle(OptionButtonStyle(isChosen: isChosen))
			.accessibilityAddTraits(isChosen ? .isSelected : [])
		}
		TextField(
			question.options.isEmpty ? "Your answer" : "Your own answer or a comment",
			text: $comment,
			axis: .vertical
		)
		.textFieldStyle(.roundedBorder)
		.lineLimit(1...6)

		HStack {
			Spacer()
			if isAnswered {
				Button("Cancel") {
					isChangingAnswer = false
				}
			}
			Button("Send Answer", action: send)
				.buttonStyle(.borderedProminent)
				.disabled(!canSend)
		}
	}

	@ViewBuilder
	private func answered(with answer: String) -> some View {
		ForEach(question.options, id: \.self) { option in
			let isChosen = question.isChosen(option, in: answer)
			optionLabel(option, isChosen: isChosen)
				.foregroundStyle(isChosen ? .primary : .secondary)
				.accessibilityAddTraits(isChosen ? .isSelected : [])
		}
		let comment = question.comment(in: answer)
		if !comment.isEmpty {
			Text(verbatim: comment)
				.textSelection(.enabled)
				.fixedSize(horizontal: false, vertical: true)
		}
		HStack {
			Label("Answered", systemImage: "checkmark.circle.fill")
				.font(.callout)
				.foregroundStyle(.secondary)
			Spacer()
			Button("Change Answer") {
				chosenOptions = Set(question.options.filter { question.isChosen($0, in: answer) })
				self.comment = comment
				isChangingAnswer = true
			}
			.disabled(chat?.canPost != true)
		}
	}

	@ViewBuilder
	private func optionLabel(_ option: String, isChosen: Bool) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 8) {
			Image(systemName: symbolName(isChosen: isChosen))
				.foregroundStyle(isChosen ? AnyShapeStyle(.blue) : AnyShapeStyle(.secondary))
				.accessibilityHidden(true)
			Text(Self.styled(option).marking(findHighlight))
				.fixedSize(horizontal: false, vertical: true)
		}
	}

	private func symbolName(isChosen: Bool) -> String {
		if question.allowsSeveral {
			isChosen ? "checkmark.square.fill" : "square"
		} else {
			isChosen ? "largecircle.fill.circle" : "circle"
		}
	}

	private func choose(_ option: String) {
		if chosenOptions.contains(option) {
			chosenOptions.remove(option)
		} else if question.allowsSeveral {
			chosenOptions.insert(option)
		} else {
			chosenOptions = [option]
		}
	}

	private func send() {
		guard canSend, let chat, let messageID else { return }
		let options = question.options.filter { chosenOptions.contains($0) }
		Task {
			if await chat.answer(question, askedIn: messageID, choosing: options, comment: comment) {
				isChangingAnswer = false
			}
		}
	}

	/// Bold text and code as written. Links are left out, because an option is something to click already.
	private static func styled(_ text: String) -> AttributedString {
		let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
		guard var styledText = try? AttributedString(markdown: text, options: options) else { return AttributedString(text) }
		styledText.link = nil
		return styledText
	}
}
