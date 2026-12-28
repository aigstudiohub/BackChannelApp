import Foundation
import SwiftUI

/// The floating box you write in. An error appears just above it, and what you wrote stays.
struct Composer: View {
	@Bindable var chat: Chat
	@State private var textHeight: CGFloat = ComposerTextView.lineHeight

	/// The box grows up to this height, then scrolls.
	private static let maximumTextHeight = ComposerTextView.lineHeight * 10

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			if let error = chat.composerError {
				Label(error, systemImage: "exclamationmark.circle.fill")
					.foregroundStyle(.red)
					.font(.callout)
					.fixedSize(horizontal: false, vertical: true)
					.padding(.horizontal, 12)
					.padding(.vertical, 7)
					.background(.regularMaterial, in: .rect(cornerRadius: 10))
			}
			inputBox
		}
	}

	@ViewBuilder
	private var inputBox: some View {
		VStack(alignment: .leading, spacing: 10) {
			if !chat.draftImages.isEmpty {
				ScrollView(.horizontal) {
					HStack(spacing: 10) {
						ForEach(chat.draftImages, id: \.self) { image in
							DraftImageView(image: image) {
								chat.removeDraftImage(image)
							}
							.disabled(chat.isPosting)
						}
					}
					.padding(.top, 6)
					.padding(.trailing, 6)
				}
				.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
			}

			HStack(alignment: .bottom, spacing: 10) {
				ComposerTextEditor(
					text: $chat.draftText,
					height: $textHeight,
					isEditable: !chat.isPosting,
					takesFocus: OpenChats.shared.takesFocus(chat),
					onFocus: { OpenChats.shared.focus(on: chat) },
					onSend: send,
					onPasteImages: attach
				)
				.frame(height: min(max(textHeight, ComposerTextView.lineHeight), Self.maximumTextHeight))
				.overlay(alignment: .topLeading) {
					if chat.draftText.isEmpty {
						Text("Message")
							.font(.system(size: ComposerTextView.fontSize))
							.foregroundStyle(.tertiary)
							.allowsHitTesting(false)
							.accessibilityHidden(true)
					}
				}
				.padding(.vertical, 4)

				Button("Send", systemImage: "arrow.up", action: send)
					.labelStyle(.iconOnly)
					.fontWeight(.semibold)
					.buttonStyle(.borderedProminent)
					.buttonBorderShape(.circle)
					.disabled(!chat.canSendDraft)
			}
		}
		.padding(.leading, 16)
		.padding(.trailing, 10)
		.padding(.vertical, 9)
		.glassEffect(.regular, in: .rect(cornerRadius: 22))
	}

	private func send() {
		guard chat.canSendDraft else { return }
		Task { await chat.sendDraft() }
	}

	private func attach(_ images: [PastedImage]) {
		Task { await chat.attach(images) }
	}
}

private struct DraftImageView: View {
	let image: URL
	let onRemove: () -> Void

	var body: some View {
		ThumbnailView(file: image, size: CGSize(width: 96, height: 64))
			.clipShape(.rect(cornerRadius: 8))
			.overlay {
				RoundedRectangle(cornerRadius: 8).strokeBorder(.separator)
			}
			.overlay(alignment: .topTrailing) {
				Button("Remove Image", systemImage: "xmark.circle.fill", action: onRemove)
					.labelStyle(.iconOnly)
					.buttonStyle(.plain)
					.symbolRenderingMode(.palette)
					.foregroundStyle(.white, .black.opacity(0.7))
					.help("Remove this image")
					.offset(x: 6, y: -6)
			}
	}
}
