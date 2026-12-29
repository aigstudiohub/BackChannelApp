import Foundation
import Observation

/// Agents that BackChannel can register its MCP helper with directly from Settings.
enum SupportedAgent: String, CaseIterable, Identifiable {
	case claudeCode
	case antigravity
	case codex
	case geminiCLI
	case copilot
	case cursor

	var id: Self { self }

	var displayName: String {
		switch self {
			case .claudeCode: "Claude Code"
			case .antigravity: "Antigravity"
			case .codex: "Codex"
			case .geminiCLI: "Gemini CLI"
			case .copilot: "GitHub Copilot"
			case .cursor: "Cursor"
		}
	}

	var defaultCollaboratorName: String {
		switch self {
			case .claudeCode: "Claude"
			case .antigravity: "Gemini"
			case .codex: "Codex"
			case .geminiCLI: "Gemini CLI"
			case .copilot: "Copilot"
			case .cursor: "Cursor"
		}
	}

	var settingsDisplayPath: String {
		switch self {
			case .claudeCode: "~/.claude.json"
			case .antigravity: "~/.gemini/config/mcp_config.json"
			case .codex: "~/.codex/config.toml"
			case .geminiCLI: "~/.gemini/settings.json"
			case .copilot: "~/.copilot/mcp-config.json"
			case .cursor: "~/.cursor/mcp.json"
		}
	}

	fileprivate var relativeConfigPath: String {
		String(settingsDisplayPath.dropFirst(2))
	}

	var connectDescription: String {
		switch self {
			case .claudeCode:
				"BackChannel will run `claude mcp add --scope user` to register the helper in ~/.claude.json. Tool approval permissions aren’t changed."
			case .antigravity:
				"BackChannel will add a “backchannel” entry to ~/.gemini/config/mcp_config.json, leaving your other servers untouched. Tool approval permissions aren’t changed."
			case .codex:
				"BackChannel will add a [mcp_servers.backchannel] entry to ~/.codex/config.toml, leaving your other settings untouched. Tool approval permissions aren’t changed."
			case .geminiCLI:
				"BackChannel will add a “backchannel” entry to ~/.gemini/settings.json, leaving your other servers untouched. Tool approval permissions aren’t changed."
			case .copilot:
				"BackChannel will add a “backchannel” entry to ~/.copilot/mcp-config.json, leaving your other servers untouched. Tool approval permissions aren’t changed."
			case .cursor:
				"BackChannel will add a “backchannel” entry to ~/.cursor/mcp.json, leaving your other servers untouched. Tool approval permissions aren’t changed."
		}
	}
}

/// Manages registering and removing the `backchannel` MCP helper for supported coding agents.
@Observable
final class AgentConnectionManager {
	static let shared = AgentConnectionManager()
	static let serverName = "backchannel"

	private(set) var connectedAgents: Set<SupportedAgent> = []
	private(set) var busyAgents: Set<SupportedAgent> = []
	var errorMessage: String?

	private init() {}

	func isConnected(_ agent: SupportedAgent) -> Bool {
		connectedAgents.contains(agent)
	}

	func isBusy(_ agent: SupportedAgent) -> Bool {
		busyAgents.contains(agent)
	}

	func refresh() {
		connectedAgents = Set(SupportedAgent.allCases.filter { Self.isConnected($0) })
	}

	func connect(_ agent: SupportedAgent) async {
		guard !busyAgents.contains(agent) else { return }
		busyAgents.insert(agent)
		errorMessage = nil
		defer {
			busyAgents.remove(agent)
			refresh()
		}

		do {
			let helperURL = try HelperInstaller.installOrUpdateIfNeeded()
			let helperPath = helperURL.path(percentEncoded: false)
			switch agent {
				case .claudeCode:
					try await Self.connectClaude(helperPath: helperPath)
				case .codex:
					try Self.connectCodex(helperPath: helperPath)
				case .antigravity:
					try Self.connectJSONServer(for: agent, entry: [
						"command": helperPath,
						"args": [String](),
						"env": ["BACKCHANNEL_WAIT_TIMEOUT_SECONDS": "1500"],
						"timeoutSeconds": 1800,
						"disabled": false,
					])
				case .geminiCLI:
					try Self.connectJSONServer(for: agent, entry: [
						"command": helperPath,
						"args": [String](),
						"env": ["BACKCHANNEL_WAIT_TIMEOUT_SECONDS": "1500"],
						"timeout": 1_800_000,
					])
				case .copilot:
					try Self.connectJSONServer(for: agent, entry: [
						"type": "local",
						"command": helperPath,
						"args": [String](),
						"env": ["BACKCHANNEL_WAIT_TIMEOUT_SECONDS": "1500"],
						"tools": ["*"],
					])
				case .cursor:
					try Self.connectJSONServer(for: agent, entry: [
						"command": helperPath,
						"args": [String](),
						"env": ["BACKCHANNEL_WAIT_TIMEOUT_SECONDS": "1500"],
					])
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	func disconnect(_ agent: SupportedAgent) async {
		guard !busyAgents.contains(agent) else { return }
		busyAgents.insert(agent)
		errorMessage = nil
		defer {
			busyAgents.remove(agent)
			refresh()
		}

		do {
			switch agent {
				case .claudeCode:
					try await Self.disconnectClaude()
				case .codex:
					try Self.disconnectCodex()
				case .antigravity, .geminiCLI, .copilot, .cursor:
					try Self.disconnectJSONServer(for: agent)
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	private static func isConnected(_ agent: SupportedAgent) -> Bool {
		switch agent {
			case .claudeCode:
				isClaudeConnected()
			case .codex:
				isCodexConnected()
			case .antigravity, .geminiCLI, .copilot, .cursor:
				isJSONServerConnected(at: configURL(for: agent))
		}
	}

	private static func configURL(for agent: SupportedAgent) -> URL {
		FileManager.default.homeDirectoryForCurrentUser
			.appending(path: agent.relativeConfigPath, directoryHint: .notDirectory)
	}

	// MARK: - Claude Code

	private static var claudeConfigURL: URL {
		configURL(for: .claudeCode)
	}

	private static func isClaudeConnected() -> Bool {
		guard let data = try? Data(contentsOf: claudeConfigURL),
		      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
		      let servers = root["mcpServers"] as? [String: Any]
		else { return false }
		return servers[serverName] != nil
	}

	private static func connectClaude(helperPath: String) async throws {
		let executable = try await findClaudeExecutable()
		// Remove any existing entry first so reconnecting updates the helper path cleanly.
		if isClaudeConnected() {
			_ = try? await runProcess(executable: executable, arguments: ["mcp", "remove", "--scope", "user", serverName])
		}
		let result = try await runProcess(
			executable: executable,
			arguments: ["mcp", "add", "--scope", "user", "--transport", "stdio", serverName, "--", helperPath]
		)
		guard result.status == 0 else {
			let detail = result.stderr.isBlank ? result.stdout : result.stderr
			throw ConnectionError.commandFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
		}
	}

	private static func disconnectClaude() async throws {
		let executable = try await findClaudeExecutable()
		let result = try await runProcess(executable: executable, arguments: ["mcp", "remove", "--scope", "user", serverName])
		guard result.status == 0 || !isClaudeConnected() else {
			let detail = result.stderr.isBlank ? result.stdout : result.stderr
			throw ConnectionError.commandFailed(detail.trimmingCharacters(in: .whitespacesAndNewlines))
		}
	}

	private static func findClaudeExecutable() async throws -> URL {
		let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
		let candidates = [
			"\(home)/.local/bin/claude",
			"/opt/homebrew/bin/claude",
			"/usr/local/bin/claude",
		]
		for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
			return URL(filePath: path)
		}
		let result = try? await runProcess(
			executable: URL(filePath: "/usr/bin/env"),
			arguments: ["which", "claude"],
			extraPath: "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
		)
		if let result, result.status == 0 {
			let path = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
			if !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) {
				return URL(filePath: path)
			}
		}
		throw ConnectionError.claudeNotFound
	}

	// MARK: - Codex

	private static func isCodexConnected() -> Bool {
		let url = configURL(for: .codex)
		guard let data = try? Data(contentsOf: url) else { return false }
		return CodexMCPConfig.isConnected(in: String(decoding: data, as: UTF8.self), serverName: serverName)
	}

	private static func connectCodex(helperPath: String) throws {
		let url = configURL(for: .codex)
		let existing = try readTextIfPresent(at: url)
		let updated = CodexMCPConfig.addingServer(named: serverName, helperPath: helperPath, to: existing)
		try writeText(updated, to: url)
	}

	private static func disconnectCodex() throws {
		let url = configURL(for: .codex)
		guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
		let existing = try readTextIfPresent(at: url)
		let updated = CodexMCPConfig.removingServer(named: serverName, from: existing)
		guard updated != existing else { return }
		try writeText(updated, to: url)
	}

	private static func readTextIfPresent(at url: URL) throws -> String {
		let path = url.path(percentEncoded: false)
		guard FileManager.default.fileExists(atPath: path) else { return "" }
		let data = try Data(contentsOf: url)
		guard let text = String(data: data, encoding: .utf8) else {
			throw ConnectionError.invalidConfig(SupportedAgent.codex.settingsDisplayPath)
		}
		return text
	}

	private static func writeText(_ text: String, to url: URL) throws {
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		try Data(text.utf8).write(to: url, options: .atomic)
	}

	// MARK: - JSON MCP Servers (Antigravity, Gemini CLI, GitHub Copilot, Cursor)

	private static func isJSONServerConnected(at url: URL) -> Bool {
		guard let data = try? Data(contentsOf: url),
		      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
		      let servers = root["mcpServers"] as? [String: Any],
		      let entry = servers[serverName] as? [String: Any]
		else { return false }
		return (entry["disabled"] as? Bool) != true
	}

	private static func connectJSONServer(for agent: SupportedAgent, entry: [String: Any]) throws {
		let url = configURL(for: agent)
		var root = try loadJSONObject(at: url, displayPath: agent.settingsDisplayPath)
		var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
		servers[serverName] = entry
		root["mcpServers"] = servers
		try writeJSONObject(root, to: url)
	}

	private static func disconnectJSONServer(for agent: SupportedAgent) throws {
		let url = configURL(for: agent)
		guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
		var root = try loadJSONObject(at: url, displayPath: agent.settingsDisplayPath)
		guard var servers = root["mcpServers"] as? [String: Any] else { return }
		servers.removeValue(forKey: serverName)
		root["mcpServers"] = servers
		try writeJSONObject(root, to: url)
	}

	private static func loadJSONObject(at url: URL, displayPath: String) throws -> [String: Any] {
		let path = url.path(percentEncoded: false)
		guard FileManager.default.fileExists(atPath: path) else { return [:] }
		let data = try Data(contentsOf: url)
		guard !data.isEmpty else { return [:] }
		guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
			throw ConnectionError.invalidConfig(displayPath)
		}
		return object
	}

	private static func writeJSONObject(_ object: [String: Any], to url: URL) throws {
		let directory = url.deletingLastPathComponent()
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let data = try JSONSerialization.data(
			withJSONObject: object,
			options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
		)
		try data.write(to: url, options: .atomic)
	}

	// MARK: - Process

	private struct ProcessResult: Sendable {
		let status: Int32
		let stdout: String
		let stderr: String
	}

	@concurrent
	private static func runProcess(
		executable: URL,
		arguments: [String],
		extraPath: String? = nil
	) async throws -> ProcessResult {
		let process = Process()
		process.executableURL = executable
		process.arguments = arguments

		if let extraPath {
			var env = ProcessInfo.processInfo.environment
			env["PATH"] = extraPath
			process.environment = env
		}

		let stdoutPipe = Pipe()
		let stderrPipe = Pipe()
		process.standardOutput = stdoutPipe
		process.standardError = stderrPipe

		try process.run()
		process.waitUntilExit()

		let stdout = String(decoding: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		let stderr = String(decoding: stderrPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		return ProcessResult(status: process.terminationStatus, stdout: stdout, stderr: stderr)
	}

	private enum ConnectionError: LocalizedError {
		case claudeNotFound
		case invalidConfig(String)
		case commandFailed(String)

		var errorDescription: String? {
			switch self {
				case .claudeNotFound:
					"Couldn’t find the `claude` CLI on this Mac."
				case .invalidConfig(let path):
					"\(path) isn’t valid JSON, so BackChannel left it unchanged."
				case .commandFailed(let detail):
					detail.isEmpty ? "The command failed." : detail
			}
		}
	}
}
