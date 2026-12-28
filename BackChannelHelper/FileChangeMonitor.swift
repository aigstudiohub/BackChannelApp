import Darwin
import Foundation

/// Watches a chat file, its parent folder, and Backchannel's support folder (for `registry.json` updates)
/// using kernel filesystem events so `wait` never polls tightly.
final class FileChangeMonitor: @unchecked Sendable {
	enum Whereabouts: Equatable, Sendable {
		case unknown
		case deleted
		case moved(URL)
	}

	private let chatURL: URL
	private let onChange: @Sendable () -> Void
	private let queue = DispatchQueue(label: "com.backchannel.helper.filewatch")
	private let stateLock = NSLock()
	private var isStopped = false
	private var fileWatch: Watch?
	private var folderWatch: Watch?
	private var supportFolderWatch: Watch?

	init(chatURL: URL, onChange: @escaping @Sendable () -> Void) {
		self.chatURL = chatURL
		self.onChange = onChange
	}

	deinit {
		stop()
	}

	func start() {
		queue.async { [weak self] in
			self?.updateWatches()
		}
	}

	func stop() {
		stateLock.lock()
		if isStopped {
			stateLock.unlock()
			return
		}
		isStopped = true
		stateLock.unlock()

		queue.async { [weak self] in
			guard let self else { return }
			self.fileWatch?.source.cancel()
			self.folderWatch?.source.cancel()
			self.supportFolderWatch?.source.cancel()
			self.fileWatch = nil
			self.folderWatch = nil
			self.supportFolderWatch = nil
		}
	}

	/// Where the watched chat file went, once its path no longer leads to it.
	func findOriginal() -> Whereabouts {
		queue.sync {
			guard let fileWatch else { return .unknown }
			var information = stat()
			guard fstat(fileWatch.descriptor, &information) == 0, information.st_nlink > 0 else { return .deleted }

			var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
			guard fcntl(fileWatch.descriptor, F_GETPATH, &buffer) == 0 else { return .deleted }
			let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
			guard FileIdentity(path: path) == fileWatch.identity, !path.contains("/.Trash") else { return .deleted }
			return .moved(URL(filePath: path).canonicalFileURL)
		}
	}

	private func handleEvent() {
		stateLock.lock()
		let stopped = isStopped
		stateLock.unlock()
		guard !stopped else { return }
		updateWatches()
		onChange()
	}

	private func updateWatches() {
		let path = chatURL.path(percentEncoded: false)

		let folderPath = nearestExistingFolder(for: chatURL).path(percentEncoded: false)
		if FileIdentity(path: folderPath) != folderWatch?.identity {
			folderWatch?.source.cancel()
			folderWatch = makeWatch(path: folderPath)
		}

		if let identity = FileIdentity(path: path), identity != fileWatch?.identity {
			fileWatch?.source.cancel()
			fileWatch = makeWatch(path: path)
		}

		let supportPath = BackchannelSupport.directory.path(percentEncoded: false)
		if FileIdentity(path: supportPath) != supportFolderWatch?.identity {
			supportFolderWatch?.source.cancel()
			supportFolderWatch = makeWatch(path: supportPath)
		}
	}

	private func nearestExistingFolder(for url: URL) -> URL {
		var folder = url.deletingLastPathComponent()
		while FileIdentity(path: folder.path(percentEncoded: false)) == nil, folder.pathComponents.count > 1 {
			folder.deleteLastPathComponent()
		}
		return folder
	}

	private func makeWatch(path: String) -> Watch? {
		let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
		guard descriptor >= 0 else { return nil }
		guard let identity = FileIdentity(descriptor: descriptor) else {
			close(descriptor)
			return nil
		}
		let source = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: descriptor,
			eventMask: [.write, .extend, .delete, .rename, .revoke, .link],
			queue: queue
		)
		source.setEventHandler { [weak self] in
			self?.handleEvent()
		}
		source.setCancelHandler {
			close(descriptor)
		}
		source.activate()
		return Watch(source: source, descriptor: descriptor, identity: identity)
	}

	private struct Watch {
		let source: any DispatchSourceFileSystemObject
		let descriptor: Int32
		let identity: FileIdentity
	}
}

/// Coalesced async wake-up primitive so filesystem events, heartbeats, and deadlines can wake `wait` immediately.
final class WakeSignal: @unchecked Sendable {
	private let lock = NSLock()
	private var pending = false
	private var continuation: CheckedContinuation<Void, Never>?

	func signal() {
		lock.lock()
		if let continuation {
			self.continuation = nil
			lock.unlock()
			continuation.resume()
		} else {
			pending = true
			lock.unlock()
		}
	}

	func wait(until deadline: ContinuousClock.Instant) async {
		if Task.isCancelled { return }
		let now = ContinuousClock.now
		guard deadline > now else { return }

		let sleepTask = Task { [weak self] in
			do {
				try await Task.sleep(until: deadline, clock: .continuous)
				guard !Task.isCancelled else { return }
				self?.signal()
			} catch {}
		}
		defer { sleepTask.cancel() }

		await withTaskCancellationHandler {
			await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
				lock.lock()
				if pending || Task.isCancelled {
					pending = false
					lock.unlock()
					continuation.resume()
				} else {
					self.continuation = continuation
					lock.unlock()
				}
			}
		} onCancel: { [weak self] in
			self?.signal()
		}
	}
}
