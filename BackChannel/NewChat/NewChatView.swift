import AppKit
import SwiftUI

/// Sets up a new chat: where it is, who's in it and what it's about.
struct NewChatView: View {
	@Bindable var draft: NewChatDraft
	/// Called after the chat has been created, so that the next one starts with an empty form.
	let onCreate: () -> Void
	@State private var creationError: String?
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 14) {
				AppMark(size: 44)
				VStack(alignment: .leading, spacing: 2) {
					Text("New Chat")
						.font(.title2.weight(.semibold))
					Text("Describe an issue and choose who works on it.")
						.foregroundStyle(.secondary)
				}
				Spacer(minLength: 0)
			}
			.padding(.horizontal, 24)
			.padding(.top, 22)
			.padding(.bottom, 6)

			Form {
				Section {
					TextField("Name", text: $draft.name, prompt: Text("Optional"))
					LabeledContent("Project folder") {
						HStack {
							Text(draft.folder?.abbreviatedPath ?? "None")
								.foregroundStyle(.secondary)
								.lineLimit(1)
								.truncationMode(.middle)
							Button("Choose…", action: chooseFolder)
						}
					}
					TextField("File name", text: $draft.fileName)
				}

				Section("You") {
					TextField("Your name", text: $draft.userName)
				}

				collaboratorsSection

				Section {
					MultilineField(title: "Issue", text: $draft.issue, height: 110)
				} footer: {
					footer("Describe what’s wrong. The agents can’t see screenshots here, so put what they show into words.")
				}

				Section {
					MultilineField(title: "Project rules", text: $draft.projectRules, height: 70)
				} footer: {
					footer("Rules the agents must follow, such as never building the app.")
				}
			}
			.formStyle(.grouped)

			Divider()
			HStack {
				Text(creationError ?? draft.problem ?? "")
					.font(.callout)
					.foregroundStyle(creationError == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
					.fixedSize(horizontal: false, vertical: true)
				Spacer()
				Button("Cancel", role: .cancel) {
					dismiss()
				}
				.keyboardShortcut(.cancelAction)
				Button("Create", action: create)
					.keyboardShortcut(.defaultAction)
					.disabled(draft.problem != nil)
			}
			.padding(16)
		}
		.frame(width: 600, height: 700)
		.onAppear { draft.refresh() }
		.onChange(of: draft.collaborators) { draft.rememberCollaborators() }
		.onChange(of: draft.editorID) { draft.rememberCollaborators() }
	}

	@ViewBuilder
	private var collaboratorsSection: some View {
		Section {
			CollaboratorBadges(draft: draft)

			let namedCollaborators = Collaborator.withDistinctNames(draft.collaborators)
			if !namedCollaborators.isEmpty {
				Picker("Who makes the changes", selection: $draft.editorID) {
					Text("Decide in the chat")
						.tag(Collaborator.ID?.none)
					ForEach(namedCollaborators) { collaborator in
						Text(collaborator.chatName)
							.tag(Collaborator.ID?.some(collaborator.id))
					}
				}
			}
		} header: {
			HStack {
				Text("Collaborators")
				Spacer()
				EarlierCollaboratorsMenu(currentCollaborators: draft.collaborators) { draft.add($0) }
			}
		} footer: {
			footer("Add every agent that takes part. To change a collaborator’s details, click its badge.")
		}
	}

	@ViewBuilder
	private func footer(_ text: LocalizedStringKey) -> some View {
		Text(text)
			.font(.callout)
			.foregroundStyle(.secondary)
			.frame(maxWidth: .infinity, alignment: .leading)
	}

	private func chooseFolder() {
		let panel = NSOpenPanel()
		panel.canChooseFiles = false
		panel.canChooseDirectories = true
		panel.canCreateDirectories = true
		panel.prompt = "Choose"
		panel.directoryURL = draft.folder
		if panel.runModal() == .OK {
			draft.folder = panel.url
		}
	}

	private func create() {
		creationError = nil
		do {
			guard let url = try draft.create() else { return }
			AppWindows.shared.openChat(at: url)
			AppWindows.shared.isShowingCollaborators = true
			dismiss()
			onCreate()
		} catch {
			creationError = error.localizedDescription
		}
	}
}
