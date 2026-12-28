import Darwin
import Foundation

/// Writes this helper process's live status to a single `flock`-locked JSON file in `status/`.
/// Because the kernel releases `flock` when the process exits or crashes for any reason,
/// Backchannel never sees a stuck "Waiting for messages" status.
final class AgentStatusWriter: @unchecked Sendable {
	private let lock = NSLock()
	private var descriptor: Int32 = -1
	private var filePath: String?
	private var currentChatPath: String?
	private var currentAgentName: String?
	private var currentState: AgentStatus.State = .connected
	private let encoder: JSONEncoder

	init() {
		let encoder = JSONEncoder()
		encoder.dateEncodingStrategy = .iso8601
		encoder.outputFormatting = [.sortedKeys]
		self.encoder = encoder
	}

	deinit {
		cleanup()
	}

	func update(chatPath: String, agentName: String, state: AgentStatus.State, model: String? = nil, effort: String? = nil) {
		lock.lock()
		defer { lock.unlock() }

		currentChatPath = chatPath
		currentAgentName = agentName
		currentState = state

		guard ensureOpenLocked() else { return }

		let status = AgentStatus(
			pid: getpid(),
			chatPath: chatPath,
			agentName: agentName,
			state: state,
			model: model,
			effort: effort,
			updatedAt: .now
		)
		guard let data = try? encoder.encode(status) else { return }

		lseek(descriptor, 0, SEEK_SET)
		var written = 0
		let bytes = Array(data)
		while written < bytes.count {
			let count = bytes[written...].withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
			if count < 0 && errno == EINTR { continue }
			guard count > 0 else { break }
			written += count
		}
		_ = ftruncate(descriptor, off_t(written))
	}

	func cleanup() {
		lock.lock()
		defer { lock.unlock() }

		if let path = filePath {
			unlink(path)
			filePath = nil
		}
		if descriptor >= 0 {
			_ = flock(descriptor, LOCK_UN)
			close(descriptor)
			descriptor = -1
		}
	}

	private func ensureOpenLocked() -> Bool {
		if descriptor >= 0 { return true }
		do {
			try BackchannelSupport.ensureDirectoriesExist()
		} catch {
			return false
		}

		let filename = "\(getpid())-\(UUID().uuidString).json"
		let url = BackchannelSupport.statusDirectoryURL.appending(path: filename, directoryHint: .notDirectory)
		let path = url.path(percentEncoded: false)
		let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
		guard fd >= 0 else { return false }

		var lockResult: Int32
		repeat {
			lockResult = flock(fd, LOCK_EX | LOCK_NB)
		} while lockResult < 0 && errno == EINTR
		guard lockResult == 0 else {
			close(fd)
			return false
		}

		descriptor = fd
		filePath = path
		return true
	}
}
