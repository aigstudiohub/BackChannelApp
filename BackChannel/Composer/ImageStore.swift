import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An image pasted into the input box, before it has a file of its own.
nonisolated enum PastedImage: Sendable {
	case data(Data)
	case file(URL)
}

/// Keeps pasted images in a folder beside the chat file, such as `DISCUSSION-images`.
nonisolated enum ImageStore {
	nonisolated enum Failure: LocalizedError {
		case unreadableImage

		var errorDescription: String? {
			"The image can’t be read."
		}
	}

	static func folder(for chat: URL) -> URL {
		let name = chat.deletingPathExtension().lastPathComponent
		return chat.deletingLastPathComponent().appending(path: "\(name)-images", directoryHint: .isDirectory)
	}

	/// The folder with this chat's images, or `nil` when there is none or another file with the same name may use it too.
	static func ownFolder(of chat: URL) -> URL? {
		let folder = Self.folder(for: chat)
		var isDirectory: ObjCBool = false
		let exists = FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory)
		guard exists, isDirectory.boolValue else { return nil }
		let name = chat.deletingPathExtension().lastPathComponent
		let siblings = try? FileManager.default.contentsOfDirectory(
			at: chat.deletingLastPathComponent(), includingPropertiesForKeys: nil
		)
		guard let siblings else { return nil }
		let isShared = siblings.contains { sibling in
			sibling.lastPathComponent != chat.lastPathComponent && sibling.deletingPathExtension().lastPathComponent == name
		}
		return isShared ? nil : folder
	}

	@concurrent
	static func save(_ image: PastedImage, for chat: URL) async throws -> URL {
		let contents: Data
		let fileExtension: String
		switch image {
			case .data(let data):
				contents = try pngData(from: data)
				fileExtension = "png"
			case .file(let url):
				contents = try Data(contentsOf: url)
				fileExtension = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
		}

		let folder = Self.folder(for: chat)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let baseName = fileName(for: .now)
		var attempt = 1
		while true {
			let name = attempt == 1 ? baseName : "\(baseName)-\(attempt)"
			let url = folder.appending(path: "\(name).\(fileExtension)")
			do {
				try contents.write(to: url, options: .withoutOverwriting)
				return url
			} catch CocoaError.fileWriteFileExists where attempt < 100 {
				attempt += 1
			}
		}
	}

	/// Deletes a copy made by `save`, and its folder when nothing else is in there.
	static func delete(_ url: URL, for chat: URL) {
		let folder = Self.folder(for: chat)
		guard url.deletingLastPathComponent().path(percentEncoded: false) == folder.path(percentEncoded: false) else { return }
		try? FileManager.default.removeItem(at: url)
		// Unlike FileManager, rmdir fails when the folder has anything in it.
		rmdir(folder.path(percentEncoded: false))
	}

	static func fileName(for date: Date) -> String {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.dateFormat = "yyyy-MM-dd-HHmmss"
		return formatter.string(from: date)
	}

	private static func pngData(from data: Data) throws -> Data {
		guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw Failure.unreadableImage }
		let pngType = UTType.png.identifier
		if CGImageSourceGetType(source) as String? == pngType { return data }
		let output = NSMutableData()
		guard let destination = CGImageDestinationCreateWithData(output, pngType as CFString, 1, nil) else {
			throw Failure.unreadableImage
		}
		CGImageDestinationAddImageFromSource(destination, source, 0, nil)
		guard CGImageDestinationFinalize(destination) else { throw Failure.unreadableImage }
		return output as Data
	}
}
