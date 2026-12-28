import AppKit
import SwiftUI

/// Selectable text whose links open where they should: code in Xcode, files in Finder, and the web in your browser.
struct MessageText: View {
	let text: AttributedString

	@Environment(\.chatFolder) private var chatFolder
	@Environment(\.findHighlight) private var findHighlight
	@State private var result: LookupResult?

	var body: some View {
		Text(text.marking(findHighlight))
			.lineSpacing(2)
			.fixedSize(horizontal: false, vertical: true)
			.textSelection(.enabled)
			.environment(\.openURL, OpenURLAction(handler: open))
			.popover(item: $result, arrowEdge: .bottom) { result in
				LookupResultView(result: result, folder: chatFolder) { file, line in
					self.result = nil
					openInXcode(file, line: line)
				}
			}
	}

	private func open(_ url: URL) -> OpenURLAction.Result {
		switch ChatLink(url: url) {
			case .web:
				return .systemAction
			case .code(let reference):
				find(reference)
				return .handled
			case .file(let path):
				showInFinder(path)
				return .handled
			case nil:
				return .discarded
		}
	}

	private func find(_ reference: CodeReference) {
		Task {
			let files = await CodeFileFinder.files(matching: reference.path, in: chatFolder)
			switch files.count {
				case 0:
					result = .message("No file named “\(reference.path)” was found in \(chatFolder.abbreviatedPath).")
				case 1:
					openInXcode(files[0], line: reference.firstLine)
				default:
					result = .choice(files, line: reference.firstLine)
			}
		}
	}

	private func openInXcode(_ file: URL, line: Int) {
		Task {
			if await !XcodeOpener.open(file, line: line) {
				result = .message("“\(file.lastPathComponent)” can’t be opened in Xcode. Check that Xcode is installed.")
			}
		}
	}

	/// Never opens the file itself, because a message could point to something that runs.
	private func showInFinder(_ path: String) {
		let expandedPath = (path as NSString).expandingTildeInPath
		let file = expandedPath.hasPrefix("/")
			? URL(filePath: expandedPath)
			: chatFolder.appending(path: expandedPath).standardizedFileURL
		if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
			NSWorkspace.shared.activateFileViewerSelecting([file])
		} else {
			result = .message("The file \(file.abbreviatedPath) can’t be found.")
		}
	}
}

nonisolated private enum LookupResult: Identifiable, Hashable {
	case choice([URL], line: Int)
	case message(String)

	var id: Self { self }
}

private struct LookupResultView: View {
	let result: LookupResult
	let folder: URL
	let open: (URL, Int) -> Void

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			switch result {
				case .message(let message):
					Text(message)
						.fixedSize(horizontal: false, vertical: true)
				case .choice(let files, let line):
					Text("Choose a File")
						.font(.headline)
					ForEach(files, id: \.self) { file in
						Button(relativePath(of: file)) {
							open(file, line)
						}
						.buttonStyle(.link)
					}
			}
		}
		.frame(maxWidth: 420, alignment: .leading)
		.padding(16)
	}

	private func relativePath(of file: URL) -> String {
		let path = file.path(percentEncoded: false)
		let folderPath = folder.path(percentEncoded: false)
		let prefix = folderPath.hasSuffix("/") ? folderPath : folderPath + "/"
		return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
	}
}
