import Darwin
import Foundation

/// Reads and updates the level-1 `# Heading` used as a chat's name at the top of its Markdown file.
nonisolated enum ChatFileTitle {
	static let defaultHeading = "Discussion"

	nonisolated enum Failure: LocalizedError {
		case agentsConnected
		case busy
		case cannotOpen(Int32)
		case cannotWrite(Int32)
		case incomplete

		var errorDescription: String? {
			switch self {
				case .agentsConnected:
					"The chat wasn’t renamed because an agent is connected. Disconnect agents and try again."
				case .busy:
					"The chat can’t be renamed while a message is being sent. Try again in a moment."
				case .cannotOpen(ENOENT):
					"The chat wasn’t renamed because the file can’t be found."
				case .cannotOpen(EACCES), .cannotOpen(EPERM):
					"The chat wasn’t renamed because you don’t have permission to change the file."
				case .cannotOpen(let code), .cannotWrite(let code):
					"The chat wasn’t renamed. \(String(cString: strerror(code)))."
				case .incomplete:
					"Only part of the file was written. Check that your disk has free space."
			}
		}
	}

	static func normalized(_ raw: String) -> String {
		raw.components(separatedBy: .newlines)
			.map { $0.trimmingCharacters(in: .whitespaces) }
			.filter { !$0.isEmpty }
			.joined(separator: " ")
			.trimmingCharacters(in: .whitespaces)
	}

	static func customName(from raw: String) -> String? {
		let clean = normalized(raw)
		guard !clean.isEmpty, clean.caseInsensitiveCompare(defaultHeading) != .orderedSame else {
			return nil
		}
		return clean
	}

	static func name(in introduction: String) -> String? {
		let lines = introduction.split(separator: "\n", omittingEmptySubsequences: false)
		guard let firstLine = lines.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
			return nil
		}
		guard let headingText = levelOneHeadingText(in: firstLine) else {
			return nil
		}
		return customName(from: headingText)
	}

	static func replacingTitle(in text: String, with rawName: String) -> String {
		let hasBOM = text.hasPrefix("\u{FEFF}")
		let bom = hasBOM ? "\u{FEFF}" : ""
		let body = hasBOM ? String(text.dropFirst()) : text
		let cleanName = customName(from: rawName)
		let headingText = cleanName ?? defaultHeading
		let newHeading = "# \(headingText)"

		var lines = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		let firstNonBlank = lines.firstIndex { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

		if let firstNonBlank, levelOneHeadingText(in: lines[firstNonBlank][...]) != nil {
			let cr = lines[firstNonBlank].hasSuffix("\r") ? "\r" : ""
			lines[firstNonBlank] = newHeading + cr
			return bom + lines.joined(separator: "\n")
		}

		guard cleanName != nil else { return text }
		let lineEnding = body.contains("\r\n") ? "\r\n" : "\n"
		if firstNonBlank == nil {
			return bom + newHeading + lineEnding
		}
		return bom + newHeading + lineEnding + lineEnding + body
	}

	@concurrent
	static func rename(to rawName: String, in url: URL) async throws {
		try renameNow(to: rawName, in: url)
	}

	static func renameNow(to rawName: String, in url: URL) throws {
		let chatPath = url.canonicalFileURL.path(percentEncoded: false)
		do {
			try ChatFileLock.withExclusiveRewriteLock(on: url) { descriptor in
				if AgentStatusIO.readLiveStatuses().contains(where: { $0.chatPath == chatPath }) {
					throw Failure.agentsConnected
				}
				let data = try ChatFileLock.readAll(from: descriptor)
				let original = String(decoding: data, as: UTF8.self)
				let updated = replacingTitle(in: original, with: rawName)
				guard updated != original else { return }

				let bytes = Array(updated.utf8)
				var offset = 0
				try bytes.withUnsafeBytes { buffer in
					guard let base = buffer.baseAddress else { return }
					while offset < bytes.count {
						let written = pwrite(descriptor, base.advanced(by: offset), bytes.count - offset, off_t(offset))
						if written < 0 {
							if errno == EINTR { continue }
							throw Failure.cannotWrite(errno)
						}
						if written == 0 {
							throw Failure.incomplete
						}
						offset += written
					}
				}

				var truncateResult: Int32
				repeat {
					truncateResult = ftruncate(descriptor, off_t(bytes.count))
				} while truncateResult < 0 && errno == EINTR
				guard truncateResult == 0 else {
					throw Failure.cannotWrite(errno)
				}
			}
		} catch let failure as MessagePoster.Failure {
			switch failure {
				case .cannotOpen(let code):
					throw Failure.cannotOpen(code)
				case .cannotWrite(let code):
					throw Failure.cannotWrite(code)
				case .incomplete:
					throw Failure.incomplete
			}
		}
	}

	/// Extracts the heading text when `line` is an ATX level-1 heading (`#`, `# ...`, or `#\t...`), otherwise `nil`.
	private static func levelOneHeadingText(in line: Substring) -> String? {
		var trimmed = line
		if trimmed.hasSuffix("\r") {
			trimmed = trimmed.dropLast()
		}
		while let first = trimmed.first, first == " " || first == "\t" {
			trimmed = trimmed.dropFirst()
		}
		if trimmed == "#" {
			return ""
		}
		guard trimmed.hasPrefix("# ") || trimmed.hasPrefix("#\t") else {
			return nil
		}
		return trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
	}
}
