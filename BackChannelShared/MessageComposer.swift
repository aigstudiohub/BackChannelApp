import Foundation

/// Prepares typed text for the file, so that it can't break the messages around it.
nonisolated enum MessageComposer {
	static func body(text: String, images: [URL] = []) -> String {
		var parts: [String] = []
		let safeText = containing(text)
		if !safeText.isEmpty {
			parts.append(safeText)
		}
		if !images.isEmpty {
			parts.append(images.map(imageLine).joined(separator: "\n\n"))
		}
		return parts.joined(separator: "\n\n")
	}

	/// Closes a code block that was left open, and puts a space before a line that would start a new message.
	static func containing(_ text: String) -> String {
		let normalized = text
			.replacingOccurrences(of: "\r\n", with: "\n")
			.replacingOccurrences(of: "\r", with: "\n")
		var safeText = ChatFileText.trimmingBlankLines(normalized)
			.split(separator: "\n", omittingEmptySubsequences: false)
			.map { MessageHeading($0) == nil ? String($0) : " \($0)" }
			.joined(separator: "\n")
		if let fence = CodeFence.unclosedFence(in: safeText) {
			safeText += "\n" + fence.closingLine
		}
		return safeText
	}

	private static func imageLine(for url: URL) -> String {
		// Angle brackets keep a path with spaces in one piece.
		let path = url.path(percentEncoded: false)
			.replacingOccurrences(of: "\\", with: "\\\\")
			.replacingOccurrences(of: "<", with: "\\<")
			.replacingOccurrences(of: ">", with: "\\>")
		return "![Screenshot](<\(path)>)"
	}
}
