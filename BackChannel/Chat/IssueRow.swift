import AppKit
import SwiftUI

/// The issue, as the first bubble in the chat. It looks like your messages, because it's what you asked for.
struct IssueRow: View {
	let introduction: ChatIntroduction
	/// The issue as Markdown.
	let source: String
	let userName: String
	let canEdit: Bool
	let onEdit: () -> Void

	var body: some View {
		VStack(alignment: .trailing, spacing: 6) {
			HStack(spacing: 7) {
				IconButton(title: "Edit Issue and Rules", systemImage: "pencil", help: "Edit the issue and rules", action: onEdit)
					.foregroundStyle(.secondary)
					.disabled(!canEdit)
				Text(userName)
					.fontWeight(.semibold)
				Text("Issue")
					.font(.callout)
					.foregroundStyle(.secondary)
				if let update = introduction.issueUpdate {
					UpdatedBadge(update: update)
				}
			}
			.lineLimit(1)
			MarkdownBlocksView(blocks: introduction.issueBlocks)
				.padding(.horizontal, 14)
				.padding(.vertical, 10)
				.background(.blue.opacity(0.16), in: .rect(cornerRadius: 16))
		}
		.padding(.leading, 100)
		.frame(maxWidth: .infinity, alignment: .trailing)
		.contentShape(.rect)
		.contextMenu {
			Button("Copy Issue") {
				copy(introduction.issueBlocks.plainText)
			}
			Button("Copy as Markdown") {
				copy(source)
			}
			Divider()
			Button("Edit Issue and Rules…", action: onEdit)
				.disabled(!canEdit)
		}
	}

	private func copy(_ text: String) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(text, forType: .string)
	}
}

/// Says when the issue or the rules were last changed.
struct UpdatedBadge: View {
	let update: BriefUpdate
	@Environment(Chat.self) private var chat: Chat?

	var body: some View {
		Text("Updated \(update.time)")
			.font(.caption)
			.monospacedDigit()
			.lineLimit(1)
			.foregroundStyle(.secondary)
			.padding(.horizontal, 7)
			.padding(.vertical, 2)
			.background(Color.primary.opacity(0.07), in: .capsule)
			.help(chat?.date(ofMessage: update.messageID)?.fullLabel ?? update.time)
	}
}
