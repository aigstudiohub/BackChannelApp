import CryptoKit
import Darwin
import Foundation

/// Copies the bundled `backchannel-mcp` helper into `~/Library/Application Support/Backchannel/backchannel-mcp`
/// so agents keep working even if BackChannel.app is moved or rebuilt.
enum HelperInstaller {
	enum Failure: LocalizedError {
		case bundledHelperMissing

		var errorDescription: String? {
			switch self {
				case .bundledHelperMissing:
					"The BackChannel helper binary isn’t inside the app bundle. Build BackChannel in Xcode first."
			}
		}
	}

	static var bundledHelperURL: URL? {
		Bundle.main.url(forAuxiliaryExecutable: "backchannel-mcp")
	}

	static var installedHelperURL: URL {
		BackchannelSupport.helperBinaryURL
	}

	@discardableResult
	static func installOrUpdateIfNeeded() throws -> URL {
		try BackchannelSupport.ensureDirectoriesExist()
		guard let sourceURL = bundledHelperURL,
		      FileManager.default.fileExists(atPath: sourceURL.path(percentEncoded: false))
		else {
			throw Failure.bundledHelperMissing
		}

		let destinationURL = installedHelperURL
		let destinationPath = destinationURL.path(percentEncoded: false)
		let sourceData = try Data(contentsOf: sourceURL)

		if let existingData = try? Data(contentsOf: destinationURL),
		   SHA256.hash(data: existingData) == SHA256.hash(data: sourceData) {
			_ = chmod(destinationPath, 0o755)
			return destinationURL
		}

		// Write to a sibling temp file and atomically rename so running helper processes are never overwritten in place.
		let tempURL = BackchannelSupport.directory.appending(
			path: ".backchannel-mcp.tmp.\(UUID().uuidString)",
			directoryHint: .notDirectory
		)
		let tempPath = tempURL.path(percentEncoded: false)
		do {
			try sourceData.write(to: tempURL, options: [])
			guard chmod(tempPath, 0o755) == 0 else {
				let code = errno
				try? FileManager.default.removeItem(at: tempURL)
				throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
			}
			guard rename(tempPath, destinationPath) == 0 else {
				let code = errno
				try? FileManager.default.removeItem(at: tempURL)
				throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
			}
		} catch {
			try? FileManager.default.removeItem(at: tempURL)
			throw error
		}
		return destinationURL
	}
}
