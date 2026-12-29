import Foundation

/// Reads and edits `[mcp_servers.<name>]` sections in Codex's `~/.codex/config.toml` while preserving unrelated
/// settings, comments, and formatting.
nonisolated enum CodexMCPConfig {
	static func isConnected(in toml: String, serverName: String) -> Bool {
		let lines = toml.split(separator: "\n", omittingEmptySubsequences: false)
		var found = false
		var inServerTable = false

		for rawLine in lines {
			let line = rawLine.hasSuffix("\r") ? rawLine.dropLast() : rawLine
			if isAnyTableHeader(line) {
				if let segments = parseTableHeader(line) {
					inServerTable = matchesServer(segments, serverName: serverName, includeSubtables: false)
					if inServerTable {
						found = true
					}
				} else {
					inServerTable = false
				}
				continue
			}

			if inServerTable, isEnabledFalse(line) {
				return false
			}
		}

		return found
	}

	static func removingServer(named serverName: String, from toml: String) -> String {
		let lines = toml.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		var kept: [String] = []
		var skipping = false
		var removedAny = false

		for line in lines {
			let trimmedLine = line.hasSuffix("\r") ? line.dropLast() : line[...]
			if isAnyTableHeader(trimmedLine) {
				if let segments = parseTableHeader(trimmedLine),
				   matchesServer(segments, serverName: serverName, includeSubtables: true) {
					skipping = true
					removedAny = true
					continue
				}
				skipping = false
			}

			if !skipping {
				kept.append(line)
			}
		}

		guard removedAny else { return toml }
		return collapsingEdgeBlankLines(kept)
	}

	static func addingServer(named serverName: String, helperPath: String, to toml: String) -> String {
		let remaining = removingServer(named: serverName, from: toml)
			.trimmingCharacters(in: .whitespacesAndNewlines)
		let escapedPath = escapeTOMLString(helperPath)
		let block = """
			[mcp_servers.\(serverName)]
			command = "\(escapedPath)"
			args = []
			tool_timeout_sec = 1800

			[mcp_servers.\(serverName).env]
			BACKCHANNEL_WAIT_TIMEOUT_SECONDS = "1500"
			"""

		if remaining.isEmpty {
			return block + "\n"
		}
		return remaining + "\n\n" + block + "\n"
	}

	private static func escapeTOMLString(_ value: String) -> String {
		value
			.replacingOccurrences(of: "\\", with: "\\\\")
			.replacingOccurrences(of: "\"", with: "\\\"")
	}

	private static func collapsingEdgeBlankLines(_ lines: [String]) -> String {
		var result: [String] = []
		for line in lines {
			let isBlank = line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
			if isBlank, result.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
				continue
			}
			result.append(line)
		}
		while result.first?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
			result.removeFirst()
		}
		while result.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
			result.removeLast()
		}
		guard !result.isEmpty else { return "" }
		return result.joined(separator: "\n") + "\n"
	}

	private static func isAnyTableHeader(_ line: Substring) -> Bool {
		let stripped = stripComment(line).trimmingCharacters(in: .whitespaces)
		return stripped.hasPrefix("[") && stripped.hasSuffix("]")
	}

	/// Parses a standard TOML `[table.path]` header (ignoring `[[array]]` headers) into unquoted key segments.
	private static func parseTableHeader(_ line: Substring) -> [String]? {
		let stripped = stripComment(line).trimmingCharacters(in: .whitespaces)
		guard stripped.hasPrefix("["), !stripped.hasPrefix("[["),
		      stripped.hasSuffix("]"), !stripped.hasSuffix("]]")
		else { return nil }

		let inner = stripped.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
		guard !inner.isEmpty else { return nil }
		return splitKeyPath(inner)
	}

	private static func matchesServer(_ segments: [String], serverName: String, includeSubtables: Bool) -> Bool {
		guard segments.count >= 2, segments[0] == "mcp_servers", segments[1] == serverName else {
			return false
		}
		return includeSubtables || segments.count == 2
	}

	private static func isEnabledFalse(_ line: Substring) -> Bool {
		let stripped = stripComment(line).trimmingCharacters(in: .whitespaces)
		guard let equalsIndex = stripped.firstIndex(of: "=") else { return false }
		let key = stripped[..<equalsIndex].trimmingCharacters(in: .whitespaces)
		let value = stripped[stripped.index(after: equalsIndex)...].trimmingCharacters(in: .whitespaces)
		return key == "enabled" && value == "false"
	}

	private static func stripComment(_ line: Substring) -> Substring {
		var quote: Character?
		var escaped = false
		for index in line.indices {
			let character = line[index]
			if escaped {
				escaped = false
				continue
			}
			if let activeQuote = quote {
				if activeQuote == "\"" && character == "\\" {
					escaped = true
				} else if character == activeQuote {
					quote = nil
				}
				continue
			}
			if character == "\"" || character == "'" {
				quote = character
			} else if character == "#" {
				return line[..<index]
			}
		}
		return line
	}

	private static func splitKeyPath(_ path: String) -> [String]? {
		var segments: [String] = []
		var current = ""
		var quote: Character?
		var escaped = false

		for character in path {
			if escaped {
				current.append(character)
				escaped = false
				continue
			}
			if let activeQuote = quote {
				if activeQuote == "\"" && character == "\\" {
					escaped = true
				} else if character == activeQuote {
					quote = nil
				} else {
					current.append(character)
				}
				continue
			}
			if character == "\"" || character == "'" {
				quote = character
			} else if character == "." {
				let segment = current.trimmingCharacters(in: .whitespaces)
				guard !segment.isEmpty else { return nil }
				segments.append(segment)
				current = ""
			} else {
				current.append(character)
			}
		}

		guard quote == nil else { return nil }
		let last = current.trimmingCharacters(in: .whitespaces)
		guard !last.isEmpty else { return nil }
		segments.append(last)
		return segments
	}
}
