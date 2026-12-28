import Foundation

/// A place in the code that a message points to, such as `TVGlassesView.swift:402-405`.
nonisolated struct CodeReference: Hashable, Sendable {
	let path: String
	let firstLine: Int
	var lastLine: Int?
}

/// What a link in a message leads to. Code and file links travel through the text in addresses of their own,
/// which a message can't contain: `init(destination:)` turns every other kind of address down.
nonisolated enum ChatLink: Hashable, Sendable {
	case web(URL)
	case code(CodeReference)
	case file(String)

	private static let codeScheme = "backchannel-code"
	private static let fileScheme = "backchannel-file"

	/// Reads the address of a Markdown link. Returns `nil` for anything that isn't a web page, an email address or a file.
	init?(destination: String) {
		let address = destination.trimmingCharacters(in: .whitespaces)
		guard !address.isEmpty, !address.hasPrefix("#") else { return nil }

		if let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) {
			self = .web(url)
			return
		}

		let isFileAddress = address.lowercased().hasPrefix("file://")
		let path = isFileAddress ? String(address.dropFirst("file://".count)) : address

		if let groups = Self.lineFragment.groups(in: path) ?? Self.lineSuffix.groups(in: path),
			let filePath = groups[1], let firstLine = groups[2].flatMap({ Int($0) }) {
			self = .code(CodeReference(
				path: Self.decoded(filePath),
				firstLine: firstLine,
				lastLine: groups[3].flatMap { Int($0) }
			))
			return
		}

		guard isFileAddress || Self.scheme.groups(in: path) == nil else { return nil }
		let withoutFragment = path.split(separator: "#", maxSplits: 1).first.map(String.init) ?? path
		self = .file(Self.decoded(withoutFragment))
	}

	/// Reads back an address made by `url`.
	init?(url: URL) {
		let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
		func value(_ name: String) -> String? {
			components?.queryItems?.first { $0.name == name }?.value
		}
		switch url.scheme {
			case Self.codeScheme:
				guard let path = value("path"), let firstLine = value("line").flatMap({ Int($0) }) else { return nil }
				self = .code(CodeReference(path: path, firstLine: firstLine, lastLine: value("end").flatMap { Int($0) }))
			case Self.fileScheme:
				guard let path = value("path") else { return nil }
				self = .file(path)
			case "http", "https", "mailto":
				self = .web(url)
			default:
				return nil
		}
	}

	var url: URL? {
		var components = URLComponents()
		components.path = "open"
		switch self {
			case .web(let url):
				return url
			case .code(let reference):
				components.scheme = Self.codeScheme
				components.queryItems = [
					URLQueryItem(name: "path", value: reference.path),
					URLQueryItem(name: "line", value: String(reference.firstLine)),
				]
				if let lastLine = reference.lastLine {
					components.queryItems?.append(URLQueryItem(name: "end", value: String(lastLine)))
				}
			case .file(let path):
				components.scheme = Self.fileScheme
				components.queryItems = [URLQueryItem(name: "path", value: path)]
		}
		return components.url
	}

	private static func decoded(_ path: String) -> String {
		path.removingPercentEncoding ?? path
	}

	private static let lineFragment = Pattern(#"^([^#]+)#L(\d{1,7})(?:C\d+)?(?:-L?(\d{1,7})(?:C\d+)?)?$"#)
	private static let lineSuffix = Pattern(#"^([^:#]*\.\w+):(\d{1,7})(?:[-–](\d{1,7}))?$"#)
	private static let scheme = Pattern(#"^([A-Za-z][A-Za-z0-9+.-]*):"#)
}

/// A regular expression that can be shared between threads.
nonisolated struct Pattern: Sendable {
	private let expression: NSRegularExpression

	init(_ pattern: String) {
		do {
			expression = try NSRegularExpression(pattern: pattern)
		} catch {
			preconditionFailure("Invalid pattern: \(pattern)")
		}
	}

	func matches(in text: String) -> [NSTextCheckingResult] {
		expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
	}

	/// The groups of the first match, with the whole match at index 0.
	func groups(in text: String) -> [String?]? {
		guard let match = matches(in: text).first else { return nil }
		return (0..<match.numberOfRanges).map { index in
			Range(match.range(at: index), in: text).map { String(text[$0]) }
		}
	}
}
