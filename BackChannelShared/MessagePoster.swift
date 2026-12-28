import Darwin
import Foundation

/// Adds messages to the end of a chat file. This is the only code that writes to an existing chat, and it can only append.
nonisolated enum MessagePoster {
	nonisolated enum Failure: LocalizedError {
		case cannotOpen(Int32)
		case cannotWrite(Int32)
		case incomplete

		var errorDescription: String? {
			switch self {
				case .cannotOpen(ENOENT):
					"The message wasn’t sent because the file can’t be found."
				case .cannotOpen(EACCES), .cannotOpen(EPERM):
					"The message wasn’t sent because you don’t have permission to change the file."
				case .cannotOpen(let code), .cannotWrite(let code):
					"The message wasn’t sent. \(String(cString: strerror(code)))."
				case .incomplete:
					"Only part of the message was written to the file. Check that your disk has free space."
			}
		}
	}

	@concurrent
	static func append(sender: String, time: String, body: String, to url: URL) async throws {
		try appendNow(sender: sender, time: time, body: body, to: url)
	}

	static func appendNow(sender: String, time: String, body: String, to url: URL) throws {
		try ChatFileLock.withExclusiveLock(on: url) { descriptor in
			try appendNow(sender: sender, time: time, body: body, toDescriptor: descriptor)
		}
	}

	/// Appends a message to an already-opened, exclusively locked chat file descriptor.
	static func appendNow(sender: String, time: String, body: String, toDescriptor descriptor: Int32) throws {
		var message = "\n\(MessageHeading.line(sender: sender, time: time))\n\n\(body)\n"
		if !endsWithLineBreak(descriptor) {
			message = "\n" + message
		}

		let bytes = Array(message.utf8)
		var writtenCount: Int
		repeat {
			writtenCount = write(descriptor, bytes, bytes.count)
		} while writtenCount < 0 && errno == EINTR
		guard writtenCount >= 0 else { throw Failure.cannotWrite(errno) }
		guard writtenCount == bytes.count else { throw Failure.incomplete }
	}

	static func currentTime(at date: Date = .now) -> String {
		let components = Calendar.current.dateComponents([.hour, .minute], from: date)
		return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
	}

	private static func endsWithLineBreak(_ descriptor: Int32) -> Bool {
		var information = stat()
		guard fstat(descriptor, &information) == 0, information.st_size > 0 else { return true }
		var lastByte: UInt8 = 0
		guard pread(descriptor, &lastByte, 1, information.st_size - 1) == 1 else { return false }
		return lastByte == 0x0A
	}
}
