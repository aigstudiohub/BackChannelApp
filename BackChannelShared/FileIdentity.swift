import Darwin
import Foundation

/// Tells whether two paths, or a path at two moments, lead to the same file.
nonisolated struct FileIdentity: Hashable, Sendable {
	let device: dev_t
	let inode: ino_t

	init?(path: String) {
		var information = stat()
		guard stat(path, &information) == 0 else { return nil }
		device = information.st_dev
		inode = information.st_ino
	}

	init?(descriptor: Int32) {
		var information = stat()
		guard fstat(descriptor, &information) == 0 else { return nil }
		device = information.st_dev
		inode = information.st_ino
	}
}
