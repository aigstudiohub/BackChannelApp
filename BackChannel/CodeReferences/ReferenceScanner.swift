import Foundation

/// Finds web addresses and code references in the text of one message.
///
/// Keeps the last file that was named, because `:125` on its own refers to that file.
nonisolated struct ReferenceScanner {
	nonisolated struct Piece: Equatable {
		let text: String
		var link: ChatLink?
	}

	private var lastFile: String?

	mutating func pieces(in text: String, isCode: Bool) -> [Piece] {
		guard !isCode, text.contains("://") else {
			return referencePieces(in: text, isCode: isCode)
		}
		var pieces: [Piece] = []
		var position = text.startIndex
		for match in Self.webAddress.matches(in: text) {
			guard let range = Range(match.range, in: text) else { continue }
			let address = Self.withoutTrailingPunctuation(text[range])
			guard let url = URL(string: String(address)) else { continue }
			pieces += referencePieces(in: String(text[position..<range.lowerBound]), isCode: false)
			pieces.append(Piece(text: String(address), link: .web(url)))
			position = address.endIndex
		}
		pieces += referencePieces(in: String(text[position...]), isCode: false)
		return pieces
	}

	private mutating func referencePieces(in text: String, isCode: Bool) -> [Piece] {
		guard !text.isEmpty else { return [] }
		var pieces: [Piece] = []
		var position = text.startIndex

		func appendText(upTo end: String.Index) {
			if position < end {
				pieces.append(Piece(text: String(text[position..<end])))
			}
			position = max(position, end)
		}
		func appendLink(_ range: Range<String.Index>, to reference: CodeReference) {
			appendText(upTo: range.lowerBound)
			pieces.append(Piece(text: String(text[range]), link: .code(reference)))
			position = range.upperBound
		}

		for match in Self.reference.matches(in: text) {
			func range(_ group: Int) -> Range<String.Index>? {
				Range(match.range(at: group), in: text)
			}
			func number(_ group: Int) -> Int? {
				range(group).flatMap { Int(text[$0]) }
			}

			if let fileName = range(Group.fileName) {
				lastFile = String(text[fileName])
				continue
			}

			let file: String
			let groups: (first: Int, last: Int, more: Int)
			if let namedFile = range(Group.file) {
				let path = String(text[namedFile])
				guard !Self.webDomains.contains((path as NSString).pathExtension.lowercased()) else { continue }
				lastFile = path
				file = path
				groups = (Group.namedFirstLine, Group.namedLastLine, Group.namedMore)
			} else if let lastFile {
				file = lastFile
				groups = (Group.bareFirstLine, Group.bareLastLine, Group.bareMore)
			} else {
				continue
			}

			guard let firstLine = number(groups.first), let wholeRange = Range(match.range, in: text) else { continue }
			let moreRange = range(groups.more)
			let linkEnd = moreRange?.lowerBound ?? wholeRange.upperBound
			appendLink(
				wholeRange.lowerBound..<linkEnd,
				to: CodeReference(path: file, firstLine: firstLine, lastLine: number(groups.last))
			)

			// In code, "File.swift:161, 186, 208-209" names three places. In a sentence, the next number may be anything.
			guard isCode, let moreRange else { continue }
			for lineMatch in Self.lineRange.matches(in: String(text[moreRange])) {
				let offset = match.range(at: groups.more).location
				func shifted(_ group: Int) -> Range<String.Index>? {
					let groupRange = lineMatch.range(at: group)
					guard groupRange.location != NSNotFound else { return nil }
					return Range(NSRange(location: groupRange.location + offset, length: groupRange.length), in: text)
				}
				guard let whole = shifted(0), let line = shifted(1).flatMap({ Int(text[$0]) }) else { continue }
				appendLink(
					whole,
					to: CodeReference(path: file, firstLine: line, lastLine: shifted(2).flatMap { Int(text[$0]) })
				)
			}
		}
		appendText(upTo: text.endIndex)
		return pieces
	}

	private static func withoutTrailingPunctuation(_ address: Substring) -> Substring {
		var address = address
		while let last = address.last, ".,;:!?)]}*_".contains(last) {
			if last == ")", address.contains("(") { break }
			address.removeLast()
		}
		return address
	}

	nonisolated private enum Group {
		static let file = 1
		static let namedFirstLine = 2
		static let namedLastLine = 3
		static let namedMore = 4
		static let bareFirstLine = 5
		static let bareLastLine = 6
		static let bareMore = 7
		static let fileName = 8
	}

	private static let webAddress = Pattern(#"https?://[^\s<>"'`]+"#)
	private static let lineRange = Pattern(#"(\d{1,6})(?:[-–](\d{1,6}))?"#)

	/// Addresses such as `example.com:8080` look like a file and a line.
	private static let webDomains: Set<String> = ["com", "org", "net", "io", "dev", "local", "app"]

	/// Names that count as a file even without a line. Anything else with a period is more likely code.
	private static let fileExtensions = [
		"swift", "m", "mm", "h", "hpp", "c", "cc", "cpp", "cs", "metal", "js", "jsx", "mjs", "ts", "tsx", "vue", "svelte",
		"py", "rb", "go", "rs", "java", "kt", "kts", "gradle", "php", "dart", "lua", "zig", "ex", "exs", "json", "yaml", "yml",
		"toml", "plist", "xml", "html", "css", "scss", "sql", "md", "txt", "sh", "zsh", "strings", "xcstrings", "storyboard",
		"xib", "pbxproj", "xcproj", "xcconfig", "entitlements", "storekit",
	]

	private static let reference: Pattern = {
		let path = #"(?:~?/)?(?:[\w@+.~-]+/)*[\w@+-][\w@+.-]*"#
		let lines = #":(\d{1,6})(?:[-–](\d{1,6}))?(?::\d{1,4})?((?:,\s*:?\d{1,6}(?:[-–]\d{1,6})?)+)?(?!\d)"#
		let named = #"(?<![\w@+.~/-])("# + path + #"\.[A-Za-z][A-Za-z0-9]{0,11})"# + lines
		let bare = #"(?<=^|[\s(\[])"# + lines
		let fileName = #"(?<![\w@+.~/-])("# + path + #"\.(?:"# + fileExtensions.joined(separator: "|") + #"))(?![\w(:]|\.\w)"#
		return Pattern("\(named)|\(bare)|\(fileName)")
	}()
}
