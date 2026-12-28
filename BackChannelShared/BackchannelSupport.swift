import Foundation

/// Shared locations in `~/Library/Application Support/Backchannel` used by both the app and the MCP helper.
nonisolated enum BackchannelSupport {
	static var directory: URL {
		FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
			.appending(path: "Backchannel", directoryHint: .isDirectory)
	}

	static var helperBinaryURL: URL {
		directory.appending(path: "backchannel-mcp", directoryHint: .notDirectory)
	}

	static var registryURL: URL {
		directory.appending(path: "registry.json", directoryHint: .notDirectory)
	}

	static var statusDirectoryURL: URL {
		directory.appending(path: "status", directoryHint: .isDirectory)
	}

	static func ensureDirectoriesExist() throws {
		let fileManager = FileManager.default
		try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
		try fileManager.createDirectory(at: statusDirectoryURL, withIntermediateDirectories: true)
	}
}

nonisolated extension URL {
	/// One spelling for each file, so that the same chat is never open or tracked twice.
	var canonicalFileURL: URL {
		standardizedFileURL.resolvingSymlinksInPath()
	}
}
