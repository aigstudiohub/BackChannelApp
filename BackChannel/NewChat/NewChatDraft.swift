import Foundation
import Observation

/// What you've entered in the New Chat form.
@Observable
final class NewChatDraft {
	var folder: URL? {
		didSet {
			suggestFileName()
			if let folder {
				defaults.set(folder.path(percentEncoded: false), forKey: Self.folderKey)
			}
		}
	}
	/// The name you'll post under in this chat.
	var userName: String
	var collaborators: [Collaborator] = [] {
		didSet {
			if !collaborators.contains(where: { $0.id == editorID }) {
				editorID = nil
			}
		}
	}
	/// The collaborator that changes the code once you've approved a plan, or `nil` to decide in the chat.
	var editorID: Collaborator.ID?
	var name = "" {
		didSet { suggestFileName() }
	}
	var issue = "" {
		didSet { suggestFileName() }
	}
	var projectRules = ""
	var fileName = "DISCUSSION.md"

	/// The names the app filled in. Once you change one, it's yours.
	@ObservationIgnored private var suggestedFileName = "DISCUSSION.md"
	@ObservationIgnored private var suggestedUserName: String
	@ObservationIgnored private let identity: UserIdentity
	@ObservationIgnored private let defaults: UserDefaults
	private static let folderKey = "newChatFolderPath"
	private static let teamKey = "newChatCollaborators"

	nonisolated private struct Team: Codable {
		let collaborators: [Collaborator]
		let editorID: Collaborator.ID?
	}

	init(identity: UserIdentity = .shared, defaults: UserDefaults = .standard) {
		self.identity = identity
		self.defaults = defaults
		userName = identity.name
		suggestedUserName = identity.name
		refresh()
	}

	/// Fills in what the last chat used, and brings the form up to date with what changed since it was last open.
	func refresh() {
		if userName == suggestedUserName {
			suggestedUserName = identity.name
			userName = suggestedUserName
		}
		if folder.map({ Self.folderExists($0) }) != true {
			folder = lastFolder()
		}
		if collaborators.isEmpty {
			fillInLastCollaborators()
		}
		suggestFileName()
	}

	/// Keeps who's in the form for the next chat, even if you cancel this one. The folder is kept as soon as you choose it.
	func rememberCollaborators() {
		let namedCollaborators = collaborators.filter { !$0.name.isBlank }
		guard !namedCollaborators.isEmpty else { return }
		let team = Team(collaborators: namedCollaborators, editorID: editorID)
		if let data = try? JSONEncoder().encode(team) {
			defaults.set(data, forKey: Self.teamKey)
		}
	}

	/// The folder you last chose here, or the one your latest chat is in.
	private func lastFolder() -> URL? {
		var folders: [URL] = []
		if let path = defaults.string(forKey: Self.folderKey) {
			folders.append(URL(filePath: path, directoryHint: .isDirectory))
		}
		for chat in OpenChats.shared.chats.reversed() {
			folders.append(chat.url.deletingLastPathComponent())
		}
		return folders.first { Self.folderExists($0) }
	}

	/// Who was last in this form, or in the latest chat that was created here.
	private func lastTeam() -> Team? {
		if let data = defaults.data(forKey: Self.teamKey), let team = try? JSONDecoder().decode(Team.self, from: data) {
			return team
		}
		let latestChat = OpenChats.shared.chats.last { !$0.collaborators.isEmpty }
		return latestChat.map { Team(collaborators: $0.collaborators, editorID: nil) }
	}

	private func fillInLastCollaborators() {
		guard let team = lastTeam() else { return }
		collaborators = team.collaborators.map(\.withoutChatNames)
		if team.collaborators.contains(where: { $0.id == team.editorID }) {
			editorID = team.editorID
		}
	}

	func add(_ collaborator: Collaborator) {
		var newCollaborator = collaborator.withoutChatNames
		newCollaborator.id = UUID()
		collaborators.append(newCollaborator)
	}

	func remove(_ collaborator: Collaborator) {
		collaborators.removeAll { $0.id == collaborator.id }
	}

	func update(_ collaborator: Collaborator) {
		guard let index = collaborators.firstIndex(where: { $0.id == collaborator.id }) else { return }
		collaborators[index] = collaborator
	}

	/// Why the chat can't be created yet, or `nil` when it can.
	var problem: String? {
		if folder == nil {
			return "Choose a project folder."
		}
		if let problem = UserIdentity.problem(withName: userName) {
			return userName.isBlank ? "Enter your name." : problem
		}
		if collaborators.isEmpty {
			return "Add at least one collaborator."
		}
		let namedCollaborators = Collaborator.withDistinctNames(collaborators)
		for (index, collaborator) in namedCollaborators.enumerated() {
			if let problem = UserIdentity.problem(withName: collaborator.name) {
				return collaborator.name.isBlank ? "Enter a name for each collaborator." : problem
			}
			let name = collaborator.chatName
			if collaborator.isNamed(userName) {
				return "You and a collaborator are both named “\(name)”. Enter different names."
			}
			if identity.isUser(name) {
				return "Messages from “\(name)” appear as yours. Enter another name for this collaborator."
			}
			if namedCollaborators[..<index].contains(where: { $0.isNamed(name) }) {
				return "Two collaborators are named “\(name)”. Enter a different name, model or effort for one of them."
			}
		}
		if fileName.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9._\-]*\.md/) == nil {
			return "The file name must end in .md. Use only letters, numbers, hyphens, periods and underscores."
		}
		return nil
	}

	/// Creates the file, remembers who's in the chat, and returns where the file is.
	func create() throws -> URL? {
		guard problem == nil, let url = folder?.appending(path: fileName).canonicalFileURL else { return nil }
		let userName = self.userName.trimmingCharacters(in: .whitespaces)
		let cleanCollaborators = self.collaborators.map(\.trimmed)
		let collaborators = Collaborator.withDistinctNames(cleanCollaborators)
		try ChatFileCreator.create(text(userName: userName, collaborators: collaborators), at: url)

		identity.rename(to: userName)
		EarlierCollaborators.shared.add(cleanCollaborators)
		rememberCollaborators()
		// Replaces what was remembered about an earlier file with the same name.
		ChatMemory.shared.save(ChatMemory.Record(userName: userName, collaborators: collaborators), for: url)
		ChatRegistryStore.shared.sync()
		return url
	}

	private func text(userName: String, collaborators: [Collaborator]) -> String {
		let names = collaborators.map { $0.chatName }
		let headingNames = names + [userName]
		let headings = headingNames.map { name in "`### \(name), 14:30`" }

		var values: [ChatTemplate.Field: String] = [:]
		values[.title] = ChatFileTitle.customName(from: name) ?? ChatFileTitle.defaultHeading
		values[.file] = fileName
		values[.participants] = names.joined(separator: ", ")
		values[.collaborators] = collaborators.map { Self.listItem(for: $0) }.joined(separator: "\n")
		values[.exampleName] = names.first ?? ""
		values[.exampleHeadings] = headings.joined(separator: ", ")
		values[.user] = userName
		values[.changes] = changesRule(for: collaborators)
		values[.projectRules] = projectRules
		if projectRules.isBlank {
			values[.projectRules] = ChatBrief.missingRules
		}
		values[.issue] = issue
		if issue.isBlank {
			values[.issue] = ChatBrief.missingIssue
		}
		return ChatTemplate.discussion.filled(with: values)
	}

	private static func listItem(for collaborator: Collaborator) -> String {
		var item = "- **\(collaborator.chatName)**"
		if !collaborator.model.isEmpty {
			item += ", \(collaborator.model)"
		}
		if !collaborator.effort.isEmpty {
			item += ", effort: \(collaborator.effort)"
		}
		if !collaborator.role.isEmpty {
			item += ". \(collaborator.role)"
		}
		return item
	}

	/// Who changes the code, once a plan is approved.
	private func changesRule(for collaborators: [Collaborator]) -> String {
		let hasReviewers = collaborators.count > 1
		if let editor = collaborators.first(where: { $0.id == editorID }) {
			return hasReviewers
				? "After the approval, only \(editor.chatName) makes the changes, and the others review them."
				: "After the approval, \(editor.chatName) makes the changes."
		}
		return hasReviewers
			? "The user also decides who makes the changes. The others review them."
			: "The user also decides who makes the changes."
	}

	private static func folderExists(_ folder: URL) -> Bool {
		var isDirectory: ObjCBool = false
		return FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isDirectory)
			&& isDirectory.boolValue
	}

	private func suggestFileName() {
		guard fileName == suggestedFileName, let folder else { return }
		suggestedFileName = Self.availableFileName(in: folder, name: name, issue: issue)
		fileName = suggestedFileName
	}

	static func availableFileName(in folder: URL, name: String = "", issue: String) -> String {
		func isAvailable(_ name: String) -> Bool {
			!FileManager.default.fileExists(atPath: folder.appending(path: name).path(percentEncoded: false))
		}
		let nameTopic = Self.topic(from: name)
		if !nameTopic.isEmpty {
			let base = "DISCUSSION-\(nameTopic)"
			if isAvailable("\(base).md") { return "\(base).md" }
			let number = (2...).first { isAvailable("\(base)-\($0).md") } ?? 2
			return "\(base)-\(number).md"
		}

		let defaultName = "DISCUSSION.md"
		if isAvailable(defaultName) { return defaultName }

		let topic = Self.topic(from: issue)
		if !topic.isEmpty, isAvailable("DISCUSSION-\(topic).md") {
			return "DISCUSSION-\(topic).md"
		}
		let base = topic.isEmpty ? "DISCUSSION" : "DISCUSSION-\(topic)"
		let number = (2...).first { isAvailable("\(base)-\($0).md") } ?? 2
		return "\(base)-\(number).md"
	}

	/// Up to four telling words from the issue, such as "glass-flashes-opening-details".
	private static func topic(from issue: String) -> String {
		let skippedWords: Set<String> = [
			"a", "an", "the", "in", "on", "at", "of", "to", "and", "or", "is", "are", "it", "its", "when", "with", "for", "from",
			"i", "we", "my", "this", "that",
		]
		let plainText = issue.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
		return plainText
			.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
			.map(String.init)
			.filter { !skippedWords.contains($0) }
			.prefix(4)
			.joined(separator: "-")
	}
}
