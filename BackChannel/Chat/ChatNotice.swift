import Foundation

/// Something that happened to the file and that you should know about.
nonisolated enum ChatNotice: Equatable {
	case moved(URL)
	case deleted
	case notFound
	case unreadable(String)
	case shortened(missingCount: Int)
	case emptied

	var message: String {
		switch self {
			case .moved(let url):
				"The file was moved to \(url.abbreviatedPath)."
			case .deleted:
				"The file was deleted."
			case .notFound:
				"The file can’t be found."
			case .unreadable(let reason):
				"The file can’t be read. \(reason)"
			case .shortened(let missingCount):
				missingCount == 1
					? "1 message is no longer in the file."
					: "\(missingCount) messages are no longer in the file."
			case .emptied:
				"The file is empty. These messages are no longer in the file."
		}
	}
}

nonisolated extension URL {
	/// The path with the home folder shortened to a tilde.
	var abbreviatedPath: String {
		(path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath
	}
}
