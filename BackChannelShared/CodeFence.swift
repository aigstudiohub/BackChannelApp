import Foundation

/// The opening line of a fenced code block.
nonisolated struct CodeFence: Hashable, Sendable {
	let marker: Character
	let length: Int
	/// How far the fence is indented, with tabs counted to the next multiple of four.
	let indentation: Int
	let isInList: Bool

	init?(content: Substring, indentation: Int, isInList: Bool) {
		guard let marker = content.first, marker == "`" || marker == "~" else { return nil }
		let length = content.prefix { $0 == marker }.count
		guard length >= 3 else { return nil }
		if marker == "`", content.dropFirst(length).contains("`") { return nil }
		self.marker = marker
		self.length = length
		self.indentation = indentation
		self.isInList = isInList
	}

	var closingLine: String {
		String(repeating: " ", count: indentation) + String(repeating: marker, count: length)
	}

	func isClosed(by line: Substring) -> Bool {
		let measured = LineIndentation(line)
		guard measured.columns < (isInList ? indentation + 4 : 4) else { return false }
		let markers = measured.content.prefix { $0 == marker }
		return markers.count >= length && measured.content.dropFirst(markers.count).isBlank
	}

	/// A block inside a list ends with the list, even when its closing line is missing.
	func isAbandoned(by line: Substring) -> Bool {
		guard isInList else { return false }
		let measured = LineIndentation(line)
		return measured.columns == 0 && !measured.content.isBlank
	}

	/// The index of the last line of the block, or `nil` when it has no end.
	func lastLineIndex(openedAt openingIndex: Int, in lines: [Substring]) -> Int? {
		var index = openingIndex + 1
		while index < lines.count {
			if isClosed(by: lines[index]) { return index }
			if isAbandoned(by: lines[index]) { return index - 1 }
			index += 1
		}
		return nil
	}

	/// The code block that's still open at the end of the text.
	static func unclosedFence(in text: String) -> CodeFence? {
		let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
		var scanner = CodeFenceScanner()
		var index = 0
		while index < lines.count {
			if let fence = scanner.fence(openedBy: lines[index]) {
				guard let lastIndex = fence.lastLineIndex(openedAt: index, in: lines) else { return fence }
				index = lastIndex
			}
			index += 1
		}
		return nil
	}
}

nonisolated struct LineIndentation {
	let columns: Int
	let content: Substring

	init(_ line: Substring) {
		var columns = 0
		var index = line.startIndex
		while index < line.endIndex {
			if line[index] == " " {
				columns += 1
			} else if line[index] == "\t" {
				columns += 4 - columns % 4
			} else {
				break
			}
			index = line.index(after: index)
		}
		self.columns = columns
		content = line[index...]
	}
}

/// Finds the lines that open a code block. Lists matter, because a fence indented by four columns or more only counts inside one.
nonisolated struct CodeFenceScanner {
	private var isInList = false
	private var isAfterBlankLine = true

	mutating func fence(openedBy line: Substring) -> CodeFence? {
		let measured = LineIndentation(line)
		var content = measured.content
		var columns = measured.columns
		guard !content.isBlank else {
			isAfterBlankLine = true
			return nil
		}
		defer { isAfterBlankLine = false }

		var startsListItem = false
		while isInList || columns < 4, let markerLength = Self.listMarkerLength(in: content) {
			startsListItem = true
			isInList = true
			let inner = LineIndentation(content.dropFirst(markerLength))
			columns += markerLength + inner.columns
			content = inner.content
		}

		if !startsListItem, columns < 2 {
			let interruptsList = content.hasPrefix("#") || content.hasPrefix("```") || content.hasPrefix("~~~")
			if isAfterBlankLine || interruptsList {
				isInList = false
			}
		}
		guard isInList || columns < 4 else { return nil }
		return CodeFence(content: content, indentation: columns, isInList: isInList)
	}

	private static func listMarkerLength(in content: Substring) -> Int? {
		guard let first = content.first else { return nil }
		let length: Int
		if first == "-" || first == "*" || first == "+" {
			length = 1
		} else {
			let digits = content.prefix { ("0"..."9").contains($0) }
			guard (1...9).contains(digits.count) else { return nil }
			let delimiter = content.dropFirst(digits.count).first
			guard delimiter == "." || delimiter == ")" else { return nil }
			length = digits.count + 1
		}
		let next = content.dropFirst(length).first
		return next == " " || next == "\t" ? length : nil
	}
}
