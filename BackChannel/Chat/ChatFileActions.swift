import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What you can do with a chat file from outside the conversation. None of it changes what's in the file.
enum ChatFileActions {
	static func copyDiscussion(_ chat: Chat) {
		let url = chat.url
		let names = chat.senderNames
		Task {
			do {
				copy(try await ChatFileCopy.text(of: url, names: names))
			} catch {
				show(error, title: "The Discussion Wasn’t Copied")
			}
		}
	}

	static func copyPath(of url: URL) {
		copy(url.path(percentEncoded: false))
	}

	static func showInFinder(_ url: URL) {
		NSWorkspace.shared.activateFileViewerSelecting([url])
	}

	static func openInDefaultApp(_ url: URL) {
		NSWorkspace.shared.open(url)
	}

	/// Moves the file and its images to the Trash, and forgets the chat.
	static func moveToTrash(_ url: URL) {
		let imagesFolder = ImageStore.ownFolder(of: url)
		do {
			try FileManager.default.trashItem(at: url, resultingItemURL: nil)
		} catch {
			show(error, title: "The Chat Wasn’t Deleted")
			return
		}
		if let chat = OpenChats.shared.chats.first(where: { $0.url == url }) {
			OpenChats.shared.close(chat)
		}
		ChatMemory.shared.remove(for: url)

		guard let imagesFolder else { return }
		do {
			try FileManager.default.trashItem(at: imagesFolder, resultingItemURL: nil)
		} catch {
			show(error, title: "The Images Folder Wasn’t Deleted")
		}
	}

	/// Asks where to put a copy of the file, then writes it.
	static func exportCopy(of chat: Chat) {
		let url = chat.url
		let names = chat.senderNames
		guard let destination = chooseDestination(for: chat, fileExtension: "md") else { return }
		Task {
			do {
				try await ChatFileCopy.copy(url, to: destination, names: names)
			} catch {
				show(error, title: "The Copy Wasn’t Exported")
			}
		}
	}

	/// Exports the messages in the format of a Claude Code session, which AI Session Viewer can open.
	static func exportConversation(_ chat: Chat) {
		guard let destination = chooseDestination(for: chat, fileExtension: "jsonl") else { return }
		let title = exportTitle(for: chat)
		let messages = chat.messages.map { message in
			ConversationExport.Message(
				sender: message.sender,
				date: chat.date(ofMessage: message.id)?.date ?? .now,
				text: message.body,
				isFromUser: UserIdentity.shared.isUser(message.sender)
			)
		}
		Task {
			do {
				let export = ConversationExport(title: title, messages: messages)
				try await export.write(to: destination)
			} catch {
				show(error, title: "The Conversation Wasn’t Exported")
			}
		}
	}

	/// The project folder and the chat name (or file name), because most chat files have the same name.
	private static func exportTitle(for chat: Chat) -> String {
		chat.name.map { "\(chat.folderName) \($0)" }
			?? "\(chat.folderName) \(chat.url.deletingPathExtension().lastPathComponent)"
	}

	private static func exportFileName(for chat: Chat) -> String {
		exportTitle(for: chat)
			.replacingOccurrences(of: "/", with: "-")
			.replacingOccurrences(of: ":", with: "-")
	}

	private static func chooseDestination(for chat: Chat, fileExtension: String) -> URL? {
		let panel = NSSavePanel()
		panel.prompt = "Export"
		panel.nameFieldLabel = "Export As:"
		panel.nameFieldStringValue = "\(exportFileName(for: chat)).\(fileExtension)"
		panel.allowedContentTypes = [UTType(filenameExtension: fileExtension)].compactMap(\.self)
		panel.canCreateDirectories = true
		guard panel.runModal() == .OK, let destination = panel.url else { return nil }

		// Exporting over an open chat would rewrite its file, which nothing in this app may do.
		let chatURLs = [chat.url] + OpenChats.shared.chats.map(\.url)
		let chatFiles = Set(chatURLs.compactMap { FileIdentity(path: $0.path(percentEncoded: false)) })
		if let existingFile = FileIdentity(path: destination.path(percentEncoded: false)), chatFiles.contains(existingFile) {
			show(ChatFileCopy.Failure.destinationIsOpenChat, title: "This File Can’t Be Replaced")
			return nil
		}
		return destination
	}

	private static func copy(_ text: String) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(text, forType: .string)
	}

	private static func show(_ error: any Error, title: String) {
		let alert = NSAlert()
		alert.messageText = title
		alert.informativeText = error.localizedDescription
		alert.runModal()
	}
}

nonisolated enum ChatFileCopy {
	nonisolated enum Failure: LocalizedError {
		case destinationIsOpenChat

		var errorDescription: String? {
			switch self {
				case .destinationIsOpenChat:
					"A chat that’s open in Backchannel uses this file. Export with another name."
			}
		}
	}

	@concurrent
	static func text(of url: URL, names: SenderNames) async throws -> String {
		let text = ChatFileText.decode(try Data(contentsOf: url))
		return names.isEmpty ? text : names.renamingHeadings(in: text)
	}

	@concurrent
	static func copy(_ url: URL, to destination: URL, names: SenderNames) async throws {
		var data = try Data(contentsOf: url)
		if !names.isEmpty {
			data = Data(names.renamingHeadings(in: ChatFileText.decode(data)).utf8)
		}
		try data.write(to: destination, options: .atomic)
	}
}

/// The commands for a chat file, shared by the header and the sidebar.
struct ChatFileButtons: View {
	let chat: Chat

	var body: some View {
		Button("Copy Discussion") {
			ChatFileActions.copyDiscussion(chat)
		}
		.disabled(chat.isFileMissing)
		Button("Copy File Path") {
			ChatFileActions.copyPath(of: chat.url)
		}
		Divider()
		Button("Show in Finder") {
			ChatFileActions.showInFinder(chat.url)
		}
		.disabled(chat.isFileMissing)
		Button("Open in Default App") {
			ChatFileActions.openInDefaultApp(chat.url)
		}
		.disabled(chat.isFileMissing)
		Divider()
		Button("Export a Copy…") {
			ChatFileActions.exportCopy(of: chat)
		}
		.disabled(chat.isFileMissing)
		Button("Export Conversation (.jsonl)…") {
			ChatFileActions.exportConversation(chat)
		}
		.disabled(chat.messages.isEmpty)
		ShareLink("Share…", item: chat.url)
			.disabled(chat.isFileMissing)
	}
}
