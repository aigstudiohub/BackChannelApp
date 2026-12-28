import Darwin
import Foundation
import MCP

private struct JoinArguments: Decodable, Sendable {
	let file: String
	let name: String
	let model: String?
	let effort: String?
}

private struct PostArguments: Decodable, Sendable {
	let message: String
	let marker: String?
	let headers_only: Bool?
	let file: String?
}

private struct WaitArguments: Decodable, Sendable {
	let marker: String?
	let headers_only: Bool?
	let timeout_seconds: Int?
	let file: String?
}

@main
enum BackChannelHelperMain {
	static func main() async {
		signal(SIGPIPE, SIG_IGN)
		signal(SIGTERM, SIG_IGN)
		signal(SIGINT, SIG_IGN)

		let statusWriter = AgentStatusWriter()
		let signalQueue = DispatchQueue(label: "com.backchannel.helper.signals")
		let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: signalQueue)
		termSource.setEventHandler {
			statusWriter.cleanup()
			exit(0)
		}
		termSource.resume()

		let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: signalQueue)
		intSource.setEventHandler {
			statusWriter.cleanup()
			exit(0)
		}
		intSource.resume()

		let session = BackchannelSession(statusWriter: statusWriter)
		let server = Server(
			info: Implementation(name: "backchannel", version: "1.0.0", title: "Backchannel"),
			instructions: "Use join once with the chat file path and your name, post to send messages safely under the file lock, and wait to listen for new replies."
		)

		await server.addTool(
			Tool(
				name: "join",
				description: "Join an open Backchannel discussion file under your assigned name and read the conversation so far.",
				inputSchema: [
					"type": "object",
					"properties": [
						"file": ["type": "string", "description": "Absolute path to the discussion Markdown file."],
						"name": ["type": "string", "description": "Your assigned collaborator name in the discussion."],
						"model": ["type": "string", "description": "Optional model name and version (e.g. \"Opus 4.6\" or \"Gemini 2.5 Pro\")."],
						"effort": ["type": "string", "description": "Optional reasoning effort level (e.g. \"High\") if known. Omit if unknown."],
					],
					"required": ["file", "name"],
				]
			),
			arguments: JoinArguments.self
		) { arguments, _ in
			await session.join(file: arguments.file, name: arguments.name, model: arguments.model, effort: arguments.effort)
		}

		await server.addTool(
			Tool(
				name: "post",
				description: "Post a message to the joined Backchannel discussion file under an exclusive lock. If someone else posted since your marker, nothing is posted and the missed messages are returned instead.",
				inputSchema: [
					"type": "object",
					"properties": [
						"message": ["type": "string", "description": "The Markdown message body to append (without the ### heading)."],
						"marker": ["type": "string", "description": "Optional marker from the last join, post, or wait result. Defaults to the last marker seen in this session."],
						"headers_only": ["type": "boolean", "description": "If true and new messages blocked this post, return only their sender and time headings without message bodies (useful during independent diagnosis)."],
						"file": ["type": "string", "description": "Optional chat file path when joined to more than one chat."],
					],
					"required": ["message"],
				]
			),
			arguments: PostArguments.self
		) { arguments, _ in
			await session.post(
				message: arguments.message,
				marker: arguments.marker,
				headersOnly: arguments.headers_only ?? false,
				file: arguments.file
			)
		}

		await server.addTool(
			Tool(
				name: "wait",
				description: "Wait until someone else posts in the joined Backchannel discussion file, the user ends the discussion, or the timeout expires.",
				inputSchema: [
					"type": "object",
					"properties": [
						"marker": ["type": "string", "description": "Optional marker from the last join, post, or wait result. Defaults to the last marker seen in this session."],
						"headers_only": ["type": "boolean", "description": "If true, return only sender and time headings without message bodies (useful while finishing your own independent diagnosis)."],
						"timeout_seconds": ["type": "integer", "description": "Optional wait limit in seconds (1-1800). Defaults to 1500s, or 150s for Antigravity/Gemini if no environment override is set."],
						"file": ["type": "string", "description": "Optional chat file path when joined to more than one chat."],
					],
				]
			),
			arguments: WaitArguments.self
		) { arguments, context in
			await session.wait(
				marker: arguments.marker,
				headersOnly: arguments.headers_only ?? false,
				timeoutSeconds: arguments.timeout_seconds,
				file: arguments.file,
				context: context
			)
		}

		do {
			try await server.start(transport: StdioTransport())
			try await server.waitUntilFinished()
			termSource.cancel()
			intSource.cancel()
			await session.shutdown()
		} catch {
			termSource.cancel()
			intSource.cancel()
			await session.shutdown()
			FileHandle.standardError.write(Data("backchannel-mcp: \(error)\n".utf8))
			exit(1)
		}
	}
}
