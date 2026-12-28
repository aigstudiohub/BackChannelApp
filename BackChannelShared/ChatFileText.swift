import Foundation

/// Turns the bytes of a chat file into text.
nonisolated enum ChatFileText {
	/// Decodes everything up to the last whole character. A character that's still being written is left for the next read.
	static func decode(_ data: Data) -> String {
		var text = String(decoding: data.prefix(completeByteCount(of: data)), as: UTF8.self)
		if text.hasPrefix("\u{FEFF}") {
			text.removeFirst()
		}
		guard text.utf8.contains(0x0D) else { return text }
		return text.replacingOccurrences(of: "\r\n", with: "\n")
	}

	/// The number of bytes before a UTF-8 character that's cut off at the end.
	static func completeByteCount(of data: Data) -> Int {
		for distance in 1...3 {
			guard distance <= data.count else { break }
			let byte = data[data.endIndex - distance]
			// A continuation byte: the start of its character is further back.
			if byte & 0xC0 == 0x80 { continue }
			let characterLength = switch byte {
				case 0xF0...: 4
				case 0xE0...: 3
				case 0xC0...: 2
				default: 1
			}
			return distance < characterLength ? data.count - distance : data.count
		}
		return data.count
	}

	/// Removes blank lines at both ends, and keeps the indentation of the first line that has text.
	static func trimmingBlankLines(_ text: String) -> String {
		let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
		guard
			let first = lines.firstIndex(where: { !$0.isBlank }),
			let last = lines.lastIndex(where: { !$0.isBlank })
		else { return "" }
		return lines[first...last].joined(separator: "\n")
	}
}

nonisolated extension Substring {
	var isBlank: Bool {
		allSatisfy(\.isWhitespace)
	}
}

nonisolated extension String {
	var isBlank: Bool {
		allSatisfy(\.isWhitespace)
	}
}
