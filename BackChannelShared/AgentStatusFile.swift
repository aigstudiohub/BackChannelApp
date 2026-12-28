import Darwin
import Foundation

/// Status record written by each running MCP helper into a flock-held file in `status/`.
nonisolated struct AgentStatus: Codable, Equatable, Sendable {
	nonisolated enum State: String, Codable, Sendable {
		case connected
		case working
		case waiting
	}

	var pid: Int32
	var chatPath: String
	var agentName: String
	var state: State
	var model: String?
	var effort: String?
	var updatedAt: Date
}

nonisolated enum AgentStatusIO {
	/// Reads every status file whose owning helper still holds its exclusive `flock`.
	/// Stale files whose lock can be acquired belong to exited or crashed helpers and are skipped (and optionally deleted).
	static func readLiveStatuses(
		in directory: URL = BackchannelSupport.statusDirectoryURL,
		cleanupStale: Bool = false
	) -> [AgentStatus] {
		guard let urls = try? FileManager.default.contentsOfDirectory(
			at: directory,
			includingPropertiesForKeys: nil,
			options: [.skipsHiddenFiles]
		) else { return [] }

		let decoder = JSONDecoder()
		decoder.dateDecodingStrategy = .iso8601

		var results: [AgentStatus] = []
		for url in urls where url.pathExtension == "json" {
			let path = url.path(percentEncoded: false)
			let descriptor = open(path, O_RDWR | O_CLOEXEC)
			guard descriptor >= 0 else { continue }

			if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
				// Lock succeeded -> owning helper process is gone.
				_ = flock(descriptor, LOCK_UN)
				close(descriptor)
				if cleanupStale {
					unlink(path)
				}
				continue
			}

			let lockError = errno
			guard lockError == EWOULDBLOCK || lockError == EAGAIN else {
				close(descriptor)
				continue
			}

			// Helper is alive and holds LOCK_EX; read its latest contents without touching the lock.
			let data = try? ChatFileLock.readAll(from: descriptor)
			close(descriptor)

			guard let data, !data.isEmpty,
			      let status = try? decoder.decode(AgentStatus.self, from: data)
			else { continue }
			results.append(status)
		}
		return results
	}
}
