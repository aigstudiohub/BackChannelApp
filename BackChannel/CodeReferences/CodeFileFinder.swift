import AppKit
import Foundation

/// Finds the file a code reference means, in the folder the chat is in.
nonisolated enum CodeFileFinder {
	private static let skippedFolders: Set<String> = [
		"build", "deriveddata", "node_modules", "pods", "carthage", "sourcepackages", "dist",
	]

	@concurrent
	static func files(matching path: String, in folder: URL) async -> [URL] {
		filesNow(matching: path, in: folder)
	}

	static func filesNow(matching path: String, in folder: URL) -> [URL] {
		let expandedPath = (path as NSString).expandingTildeInPath
		if expandedPath.hasPrefix("/") {
			return isFile(expandedPath) ? [URL(filePath: expandedPath)] : []
		}

		let wantedComponents = path.split(separator: "/").map(String.init).filter { $0 != "." }
		guard let fileName = wantedComponents.last else { return [] }

		// A path with folders in it is exact when it starts at the chat's folder.
		if wantedComponents.count > 1 {
			let exact = folder.appending(path: path).standardizedFileURL
			if isFile(exact.path(percentEncoded: false)) { return [exact] }
		}

		let enumerator = FileManager.default.enumerator(
			at: folder,
			includingPropertiesForKeys: [.isDirectoryKey],
			options: [.skipsHiddenFiles, .skipsPackageDescendants]
		)
		var matches: [URL] = []
		while let file = enumerator?.nextObject() as? URL {
			if Task.isCancelled { return [] }
			let name = file.lastPathComponent
			if skippedFolders.contains(name.lowercased()), isFolder(file) {
				enumerator?.skipDescendants()
			} else if name == fileName, !isFolder(file), file.pathComponents.suffix(wantedComponents.count) == wantedComponents[...] {
				matches.append(file)
			}
		}
		return matches.sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) }
	}

	private static func isFolder(_ url: URL) -> Bool {
		(try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
	}

	private static func isFile(_ path: String) -> Bool {
		var isDirectory: ObjCBool = false
		return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
	}
}

/// Opens a file at a line in Xcode.
nonisolated enum XcodeOpener {
	static func open(_ file: URL, line: Int) async -> Bool {
		await withCheckedContinuation { continuation in
			let process = Process()
			process.executableURL = URL(filePath: "/usr/bin/xed")
			process.arguments = ["--line", String(line), file.path(percentEncoded: false)]
			process.standardOutput = FileHandle.nullDevice
			process.standardError = FileHandle.nullDevice
			process.terminationHandler = { finishedProcess in
				continuation.resume(returning: finishedProcess.terminationStatus == 0)
			}
			do {
				try process.run()
			} catch {
				process.terminationHandler = nil
				continuation.resume(returning: false)
			}
		}
	}
}
