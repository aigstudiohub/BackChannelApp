import Darwin
import Foundation

/// Advisory `flock` coordination shared by Backchannel and every MCP helper instance.
nonisolated enum ChatFileLock {
	private static let maxOpenAttempts = 3

	/// Opens an existing file for append/write, acquires an exclusive `flock`, verifies its inode still matches
	/// the path (handling atomic replacement while waiting), and invokes `body` with the locked descriptor.
	static func withExclusiveLock<T>(on url: URL, _ body: (Int32) throws -> T) throws -> T {
		try withLock(on: url, openFlags: O_RDWR | O_APPEND | O_CLOEXEC, lockOperation: LOCK_EX, body)
	}

	/// Opens an existing file for read/write (without `O_APPEND`), acquires an exclusive `flock`, verifies its inode
	/// still matches the path, and invokes `body` with the locked descriptor.
	static func withExclusiveRewriteLock<T>(on url: URL, _ body: (Int32) throws -> T) throws -> T {
		try withLock(on: url, openFlags: O_RDWR | O_CLOEXEC, lockOperation: LOCK_EX, body)
	}

	/// Opens an existing file read-only, acquires a shared `flock`, verifies its inode still matches
	/// the path, and invokes `body` with the locked descriptor.
	static func withSharedLock<T>(on url: URL, _ body: (Int32) throws -> T) throws -> T {
		try withLock(on: url, openFlags: O_RDONLY | O_CLOEXEC, lockOperation: LOCK_SH, body)
	}

	/// Reads the entire contents of `descriptor` starting at offset 0 using `pread` so `O_APPEND` writes are unaffected.
	static func readAll(from descriptor: Int32) throws -> Data {
		var information = stat()
		guard fstat(descriptor, &information) == 0 else {
			throw MessagePoster.Failure.cannotOpen(errno)
		}
		let totalSize = Int(information.st_size)
		guard totalSize > 0 else { return Data() }

		var data = Data(count: totalSize)
		var offset = 0
		try data.withUnsafeMutableBytes { buffer in
			guard let base = buffer.baseAddress else { return }
			while offset < totalSize {
				let readCount = pread(descriptor, base.advanced(by: offset), totalSize - offset, off_t(offset))
				if readCount < 0 {
					if errno == EINTR { continue }
					throw MessagePoster.Failure.cannotOpen(errno)
				}
				if readCount == 0 {
					break
				}
				offset += readCount
			}
		}
		if offset < totalSize {
			data.removeSubrange(offset..<totalSize)
		}
		return data
	}

	private static func withLock<T>(
		on url: URL,
		openFlags: Int32,
		lockOperation: Int32,
		_ body: (Int32) throws -> T
	) throws -> T {
		let path = url.path(percentEncoded: false)
		for _ in 0..<maxOpenAttempts {
			// Without O_CREAT, a missing file fails instead of silently creating a new one.
			let descriptor = open(path, openFlags)
			guard descriptor >= 0 else {
				throw MessagePoster.Failure.cannotOpen(errno)
			}

			var locked = false
			defer {
				if locked {
					_ = flock(descriptor, LOCK_UN)
				}
				close(descriptor)
			}

			var lockResult: Int32
			repeat {
				lockResult = flock(descriptor, lockOperation)
			} while lockResult < 0 && errno == EINTR
			guard lockResult == 0 else {
				throw MessagePoster.Failure.cannotOpen(errno)
			}
			locked = true

			guard let openIdentity = FileIdentity(descriptor: descriptor) else {
				throw MessagePoster.Failure.cannotOpen(errno)
			}
			guard let pathIdentity = FileIdentity(path: path) else {
				throw MessagePoster.Failure.cannotOpen(ENOENT)
			}
			if openIdentity == pathIdentity {
				return try body(descriptor)
			}
			// Path was atomically replaced while waiting for the lock; close and retry.
		}
		throw MessagePoster.Failure.cannotOpen(ENOENT)
	}
}
