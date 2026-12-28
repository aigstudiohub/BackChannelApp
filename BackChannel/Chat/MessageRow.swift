import AppKit
import SwiftUI

struct MessageRow: View {
	let message: ChatMessage
	let date: MessageDate?
	/// The sender's place in the agent palette, or `nil` for your own messages.
	let colorPosition: Int?
	/// The question that this message answers.
	var answeredQuestion: AnsweredQuestion?
	/// When that question was asked.
	var questionDate: MessageDate?
	var onShowMessage: @MainActor (ChatMessage.ID) -> Void = { _ in }

	@State private var isHovering = false
	@Environment(\.findHighlight) private var findHighlight

	var body: some View {
		Group {
			if let colorPosition {
				agentMessage(color: AgentColors.color(at: colorPosition))
			} else {
				ownMessage
			}
		}
		.contentShape(.rect)
		.contextMenu { copyButtons }
		.onHover { isHovering = $0 }
	}

	/// Agents write long, technical messages, so they get the whole column and no bubble.
	@ViewBuilder
	private func agentMessage(color: Color) -> some View {
		HStack(alignment: .top, spacing: 12) {
			AgentAvatar(name: message.sender, color: color, size: 28)
			VStack(alignment: .leading, spacing: 6) {
				HStack(spacing: 7) {
					senderAndTime
					copyMenu
				}
				.frame(minHeight: 28)
				MarkdownBlocksView(blocks: message.blocks)
					.environment(\.questionMessageID, message.id)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	@ViewBuilder
	private var ownMessage: some View {
		VStack(alignment: .trailing, spacing: 6) {
			HStack(spacing: 7) {
				copyMenu
				senderAndTime
			}
			VStack(alignment: .leading, spacing: 6) {
				if let answeredQuestion {
					askerLine(for: answeredQuestion)
				}
				MarkdownBlocksView(blocks: ownBlocks)
			}
			.padding(.horizontal, 14)
			.padding(.vertical, 10)
			.background(.blue.opacity(0.16), in: .rect(cornerRadius: 16))
		}
		.padding(.leading, 100)
		.frame(maxWidth: .infinity, alignment: .trailing)
	}

	private var ownBlocks: [MarkdownBlock] {
		answeredQuestion?.isNamedInMessage == true ? message.blocks.withoutAnswerReference : message.blocks
	}

	/// Says whose question this answers. Clicking it goes to the question.
	@ViewBuilder
	private func askerLine(for question: AnsweredQuestion) -> some View {
		let line = Text(AttributedString("\(question.asker) asked at \(question.time)").marking(findHighlight))
			.font(.callout.weight(.semibold))
		if let messageID = question.messageID {
			Button {
				onShowMessage(messageID)
			} label: {
				HStack(alignment: .firstTextBaseline, spacing: 5) {
					line
					Image(systemName: "arrow.up")
						.font(.caption.weight(.semibold))
						.foregroundStyle(.secondary)
						.accessibilityHidden(true)
				}
				.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.help("Go to the question\n\(questionDate?.fullLabel ?? question.time)")
			.accessibilityHint("Goes to the question")
		} else {
			line
		}
	}

	@ViewBuilder
	private var senderAndTime: some View {
		Text(message.sender)
			.fontWeight(.semibold)
		Text(message.time)
			.font(.callout)
			.monospacedDigit()
			.foregroundStyle(.secondary)
			.help(date?.fullLabel ?? message.time)
	}

	/// The same commands as the right-click menu, which selectable text replaces with its own.
	@ViewBuilder
	private var copyMenu: some View {
		EllipsisMenu(size: 24, help: "Copy this message") {
			copyButtons
		}
		.opacity(isHovering ? 1 : 0)
	}

	@ViewBuilder
	private var copyButtons: some View {
		Button("Copy Message") {
			copy(message.blocks.plainText)
		}
		Button("Copy as Markdown") {
			copy(message.source)
		}
	}

	private func copy(_ text: String) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(text, forType: .string)
	}
}
