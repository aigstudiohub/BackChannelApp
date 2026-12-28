import Darwin
import Foundation

/// Reports every change to a chat file, whichever program makes it.
///
/// Watches the file and its folder with system events, so nothing is polled. After each event it checks whether
/// the path still leads to the file it watches, because many editors save by putting a new file in its place.
final class ChatFileWatcher {
	enum Whereabouts: Equatable {
		case unknown
		case deleted
		case moved(URL)
	}

	let url: URL
	private let onChange: () -> Void
	private var fileWatch: Watch?
	private var folderWatch: Watch?

	init(url: URL, onChange: @escaping () -> Void) {
		self.url = url
		self.onChange = onChange
	}

	isolated deinit {
		stop()
	}

	func start() {
		updateWatches()
	}

	func stop() {
		fileWatch?.source.cancel()
		folderWatch?.source.cancel()
		fileWatch = nil
		folderWatch = nil
	}

	/// Where the watched file went, once its path no longer leads to it.
	func findOriginal() -> Whereabouts {
		guard let fileWatch else { return .unknown }
		var information = stat()
		guard fstat(fileWatch.descriptor, &information) == 0, information.st_nlink > 0 else { return .deleted }

		var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
		guard fcntl(fileWatch.descriptor, F_GETPATH, &buffer) == 0 else { return .deleted }
		let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
		guard FileIdentity(path: path) == fileWatch.identity, !path.contains("/.Trash") else { return .deleted }
		return .moved(URL(filePath: path).canonicalFileURL)
	}

	private func handleEvent() {
		updateWatches()
		onChange()
	}

	private func updateWatches() {
		let path = url.path(percentEncoded: false)
		// The folder comes first, so that a file created right after this is still reported.
		let folderPath = nearestExistingFolder().path(percentEncoded: false)
		if FileIdentity(path: folderPath) != folderWatch?.identity {
			folderWatch?.source.cancel()
			folderWatch = makeWatch(path: folderPath)
		}

		// While the path leads nowhere, the old file stays watched: its descriptor tells where it went.
		if let identity = FileIdentity(path: path), identity != fileWatch?.identity {
			fileWatch?.source.cancel()
			fileWatch = makeWatch(path: path)
		}
	}

	/// The chat's folder or, when that's gone too, the closest one above it.
	private func nearestExistingFolder() -> URL {
		var folder = url.deletingLastPathComponent()
		while FileIdentity(path: folder.path(percentEncoded: false)) == nil, folder.pathComponents.count > 1 {
			folder.deleteLastPathComponent()
		}
		return folder
	}

	private func makeWatch(path: String) -> Watch? {
		let descriptor = open(path, O_EVTONLY)
		guard descriptor >= 0 else { return nil }
		guard let identity = FileIdentity(descriptor: descriptor) else {
			close(descriptor)
			return nil
		}
		let source = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: descriptor,
			eventMask: [.write, .extend, .attrib, .delete, .rename, .revoke, .link],
			queue: .main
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
