import AppKit
import SwiftUI

/// Who's in the chat, and the prompt that brings each of them in.
struct CollaboratorsSidebar: View {
	let chat: Chat?
	@State private var edit: Edit?

	/// What the open form is for.
	private struct Edit: Identifiable {
		let id = UUID()
		let chat: Chat
		let original: Collaborator?
		let entry: Collaborator
	}

	var body: some View {
		Group {
			content
		}
		.sheet(item: $edit) { edit in
			ChatCollaboratorEditor(chat: edit.chat, original: edit.original, entry: edit.entry)
		}
	}

	@ViewBuilder
	private var content: some View {
		let collaborators = chat?.allCollaborators ?? []
		if let chat, !collaborators.isEmpty {
			ScrollView {
				VStack(alignment: .leading, spacing: 14) {
					VStack(alignment: .leading, spacing: 4) {
						HStack(spacing: 4) {
							Text("Collaborators")
								.font(.headline)
							Spacer(minLength: 0)
							IconButton(title: "Add Collaborator", systemImage: "plus", help: "Add a collaborator to this chat") {
								add(Collaborator(), to: chat)
							}
							EarlierCollaboratorsMenu(currentCollaborators: collaborators) { add($0, to: chat) }
						}
						Text(chat.url.deletingLastPathComponent().lastPathComponent)
							.font(.callout.weight(.medium))
						Text("To bring an agent into the chat, copy its prompt and paste it into that agent.")
							.font(.callout)
							.foregroundStyle(.secondary)
							.fixedSize(horizontal: false, vertical: true)
					}
					ForEach(collaborators, id: \.chatName) { collaborator in
						CollaboratorCard(
							collaborator: collaborator,
							color: color(of: collaborator, in: chat),
							liveState: AgentStatusMonitor.shared.state(for: collaborator, in: chat),
							lastPostDate: chat.lastPostDate(for: collaborator),
							canRemove: chat.canPost,
							prompt: ChatPrompt.text(
								for: collaborator,
								among: collaborators,
								file: chat.url,
								userName: chat.userName,
								explainsQuestions: !chat.isCreatedHere
							)
						) {
							edit = Edit(chat: chat, original: collaborator, entry: collaborator)
						} onRemove: {
							Task { await chat.remove(collaborator) }
						}
					}
				}
				.padding(16)
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.id(chat.id)
			.modifier(PlainSidebarText())
		} else {
			ContentUnavailableView {
				Label("No Collaborators", systemImage: "person.2")
			} description: {
				Text(chat == nil ? "Select a chat to see who’s in it." : "Agents appear here after you add them or they post a message.")
			} actions: {
				if let chat {
					Button("Add Collaborator") {
						add(Collaborator(), to: chat)
					}
				}
			}
		}
	}

	/// Opens the form for a new collaborator, filled in with an earlier one if you chose one.
	private func add(_ collaborator: Collaborator, to chat: Chat) {
		var entry = collaborator.withoutChatNames
		entry.id = UUID()
		edit = Edit(chat: chat, original: nil, entry: entry)
	}

	/// The color the agent has in the chat, or the one it will most likely get.
	private func color(of collaborator: Collaborator, in chat: Chat) -> Color {
		let sender = chat.agentColorPositions.first { collaborator.isNamed($0.key) }
		return AgentColors.color(at: sender?.value ?? AgentColors.preferredPosition(for: collaborator.chatName))
	}
}

/// The toolbar button for the sidebar. It stays highlighted while the sidebar is open.
struct CollaboratorsToggle: View {
	@Binding var isOn: Bool

	var body: some View {
		Toggle(isOn: $isOn) {
			Label("Collaborators", systemImage: isOn ? "person.2.fill" : "person.2")
		}
		.toggleStyle(.button)
		.help(isOn ? "Hide the collaborators" : "Show the collaborators and their prompts")
	}
}

/// Draws the text like the text in the chat. On the sidebar's translucent material, the system blends text with what's
/// behind it, which makes small letters look jagged on a display that isn't Retina.
private struct PlainSidebarText: ViewModifier {
	func body(content: Content) -> some View {
		content
			.environment(\.backgroundMaterial, nil)
			.background(Color(nsColor: .windowBackgroundColor), ignoresSafeAreaEdges: .all)
	}
}

private struct CollaboratorCard: View {
	let collaborator: Collaborator
	let color: Color
	let liveState: AgentStatus.State?
	let lastPostDate: MessageDate?
	let canRemove: Bool
	let prompt: String
	let onEdit: () -> Void
	let onRemove: () -> Void
	@State private var isPromptShown = false
	@State private var isConfirmingRemoval = false
	@State private var wasCopied = false

	private var statusColor: Color {
		switch liveState {
			case .working: .orange
			case .waiting, .connected: .green
			case nil: .secondary.opacity(0.4)
		}
	}

	private var statusText: String {
		switch liveState {
			case .working:
				return "Working…"
			case .waiting:
				return "Waiting for messages"
			case .connected:
				return "Connected"
			case nil:
				guard let lastPostDate else {
					return "Hasn’t posted yet"
				}
				let label = FileChangeDate.shortLabel(for: lastPostDate.date)
				let display = label == String(localized: "Yesterday") ? label.lowercased() : label
				return "Last posted \(display)"
		}
	}

	private var statusHelp: String? {
		guard liveState == nil else { return nil }
		return lastPostDate?.fullLabel
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack(alignment: .top, spacing: 10) {
				AgentAvatar(name: collaborator.chatName, color: color, size: 30)
				VStack(alignment: .leading, spacing: 2) {
					Text(collaborator.chatName)
						.fontWeight(.semibold)
						.lineLimit(2)
					if !collaborator.modelAndEffort.isEmpty {
						Text(collaborator.modelAndEffort)
							.font(.callout)
							.foregroundStyle(.secondary)
							.lineLimit(2)
					}
					HStack(spacing: 5) {
						Circle()
							.fill(statusColor)
							.frame(width: 7, height: 7)
							.accessibilityHidden(true)
						Text(statusText)
							.font(.caption)
							.foregroundStyle(.secondary)
							.lineLimit(1)
							.fixedSize()
					}
					.help(statusHelp ?? "")
				}
				Spacer(minLength: 0)
			}
			.help(collaborator.details)
			if !collaborator.role.isBlank {
				Text(collaborator.role)
					.font(.callout)
					.fixedSize(horizontal: false, vertical: true)
			}
			// In a row of its own, so that neither the name nor a button is cut off in a narrow sidebar.
			HStack(spacing: 8) {
				Button("Edit…", action: onEdit)
					.fixedSize()
				Button(action: copyPrompt) {
					Text(wasCopied ? "Copied" : "Copy Prompt")
						.lineLimit(1)
						.frame(maxWidth: .infinity)
				}
			}
			DisclosureGroup("Prompt", isExpanded: $isPromptShown) {
				Text(prompt)
					.font(.callout)
					.textSelection(.enabled)
					.fixedSize(horizontal: false, vertical: true)
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.top, 4)
			}
			.font(.callout)
		}
		.padding(14)
		.background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 12))
		.overlay {
			RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08))
		}
		.contentShape(.rect(cornerRadius: 12))
		.contextMenu {
			Button("Edit…", action: onEdit)
			Button("Copy Name and Details") {
				NSPasteboard.general.clearContents()
				NSPasteboard.general.setString(collaborator.details, forType: .string)
			}
			Divider()
			Button("Remove…", role: .destructive) {
				isConfirmingRemoval = true
			}
			.disabled(!canRemove)
		}
		.removalConfirmation(for: collaborator, isPresented: $isConfirmingRemoval, onRemove: onRemove)
		.onChange(of: prompt) { wasCopied = false }
		.task(id: wasCopied) {
			guard wasCopied else { return }
			try? await Task.sleep(for: .seconds(2))
			guard !Task.isCancelled else { return }
			wasCopied = false
		}
	}

	private func copyPrompt() {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(prompt, forType: .string)
		wasCopied = true
	}
}
