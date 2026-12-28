import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// An AppKit text view, because SwiftUI's own field can't reliably catch a pasted image.
struct ComposerTextEditor: NSViewRepresentable {
	@Binding var text: String
	@Binding var height: CGFloat
	let isEditable: Bool
	/// Whether you can start typing as soon as the box appears.
	let takesFocus: Bool
	let onFocus: () -> Void
	let onSend: () -> Void
	let onPasteImages: ([PastedImage]) -> Void

	func makeCoordinator() -> Coordinator {
		Coordinator(self)
	}

	func makeNSView(context: Context) -> NSScrollView {
		let textView = ComposerTextView.make()
		textView.delegate = context.coordinator
		textView.string = text
		textView.takesFocus = takesFocus

		let scrollView = NSScrollView()
		scrollView.drawsBackground = false
		scrollView.hasVerticalScroller = true
		scrollView.autohidesScrollers = true
		scrollView.scrollerStyle = .overlay
		scrollView.documentView = textView
		return scrollView
	}

	func updateNSView(_ scrollView: NSScrollView, context: Context) {
		context.coordinator.parent = self
		guard let textView = scrollView.documentView as? ComposerTextView else { return }
		let coordinator = context.coordinator
		textView.onPasteImages = onPasteImages
		textView.onFocus = onFocus
		if textView.takesFocus != takesFocus {
			textView.takesFocus = takesFocus
			if takesFocus {
				textView.takeOverTyping()
			}
		}
		textView.onHeightChange = { [weak coordinator] height in
			coordinator?.updateHeight(height)
		}
		if textView.isEditable != isEditable {
			textView.isEditable = isEditable
		}
		// Text that an input method is still composing belongs to the input method.
		if textView.string != text, !textView.hasMarkedText() {
			textView.string = text
			textView.undoManager?.removeAllActions()
			textView.reportHeight()
		}
	}

	final class Coordinator: NSObject, NSTextViewDelegate {
		var parent: ComposerTextEditor

		init(_ parent: ComposerTextEditor) {
			self.parent = parent
		}

		func updateHeight(_ height: CGFloat) {
			// The text view can report its height during a view update, when state can't change.
			Task {
				if parent.height != height {
					parent.height = height
				}
			}
		}

		func textDidChange(_ notification: Notification) {
			guard let textView = notification.object as? ComposerTextView else { return }
			parent.text = textView.string
			textView.reportHeight()
		}

		/// Return arrives here only when no input method needs it to confirm text.
		func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
			guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
			if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
				textView.insertNewlineIgnoringFieldEditor(nil)
			} else {
				parent.onSend()
			}
			return true
		}
	}
}

final class ComposerTextView: NSTextView {
	static let fontSize: CGFloat = 14
	private static let messageFont = NSFont.systemFont(ofSize: fontSize)
	static let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: messageFont))

	var onPasteImages: ([PastedImage]) -> Void = { _ in }
	var onHeightChange: (CGFloat) -> Void = { _ in }
	var onFocus: () -> Void = {}
	var takesFocus = true
	private var reportedHeight: CGFloat = 0

	static func make() -> ComposerTextView {
		let textView = ComposerTextView(usingTextLayoutManager: false)
		textView.font = messageFont
		textView.textColor = .labelColor
		textView.drawsBackground = false
		textView.isRichText = false
		textView.importsGraphics = false
		textView.allowsUndo = true
		// Messages often contain code, which these would change.
		textView.isAutomaticQuoteSubstitutionEnabled = false
		textView.isAutomaticDashSubstitutionEnabled = false
		textView.isAutomaticTextReplacementEnabled = false
		textView.isAutomaticSpellingCorrectionEnabled = false
		textView.textContainerInset = .zero
		textView.textContainer?.lineFragmentPadding = 0
		textView.textContainer?.widthTracksTextView = true
		textView.isVerticallyResizable = true
		textView.isHorizontallyResizable = false
		textView.autoresizingMask = [.width]
		textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		textView.setAccessibilityLabel("Message")
		return textView
	}

	func reportHeight() {
		guard let textContainer, let layoutManager else { return }
		layoutManager.ensureLayout(for: textContainer)
		let height = max(ceil(layoutManager.usedRect(for: textContainer).height), Self.lineHeight)
		guard height != reportedHeight else { return }
		reportedHeight = height
		onHeightChange(height)
	}

	override func setFrameSize(_ newSize: NSSize) {
		let widthChanged = newSize.width != frame.width
		super.setFrameSize(newSize)
		if widthChanged {
			reportHeight()
		}
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		if takesFocus {
			window?.makeFirstResponder(self)
		}
	}

	/// Moves the insertion point here from another chat's box, so that you never type in a chat that isn't selected.
	/// Selected text and an answer you're writing keep the focus.
	func takeOverTyping() {
		// Not during a view update.
		Task { [weak self] in
			guard let self, takesFocus, let window, window.firstResponder is ComposerTextView else { return }
			window.makeFirstResponder(self)
		}
	}

	override func becomeFirstResponder() -> Bool {
		guard super.becomeFirstResponder() else { return false }
		// This can happen during a view update, when state can't change.
		Task { [weak self] in
			guard let self, window?.firstResponder === self else { return }
			onFocus()
		}
		return true
	}

	// MARK: Pasting

	override func paste(_ sender: Any?) {
		let images = Self.images(on: .general)
		if images.isEmpty {
			pasteAsPlainText(sender)
		} else {
			onPasteImages(images)
		}
	}

	/// A text view without images turns Paste off when the clipboard has only an image.
	override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
		if item.action == #selector(paste(_:)), isEditable, !Self.images(on: .general).isEmpty {
			return true
		}
		return super.validateUserInterfaceItem(item)
	}

	/// The images on the clipboard. Text wins when there's both, because many apps add a picture of the text they copy.
	private static func images(on pasteboard: NSPasteboard) -> [PastedImage] {
		let options: [NSPasteboard.ReadingOptionKey: Any] = [
			.urlReadingFileURLsOnly: true,
			.urlReadingContentsConformToTypes: [UTType.image.identifier],
		]
		if let files = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !files.isEmpty {
			return files.map(PastedImage.file)
		}
		guard pasteboard.availableType(from: [.string]) == nil,
			let type = pasteboard.availableType(from: [.png, .tiff]),
			let data = pasteboard.data(forType: type)
		else { return [] }
		return [.data(data)]
	}
}
