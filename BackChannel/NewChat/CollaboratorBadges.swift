import AppKit
import SwiftUI

/// Everyone who takes part in the new chat, as badges. Clicking a badge opens its details next to it.
struct CollaboratorBadges: View {
	let draft: NewChatDraft
	private let connections = AgentConnectionManager.shared
	/// What the open popover is for.
	@State private var target: Target?
	/// What's in the popover. The badges change once it closes, so that they don't move while you type.
	@State private var entry = Collaborator()

	private enum Target: Equatable {
		case new
		case existing(Collaborator.ID)
	}

	private var connectedAgents: [SupportedAgent] {
		SupportedAgent.allCases.filter { connections.isConnected($0) }
	}

	var body: some View {
		FlowLayout(spacing: 8) {
			ForEach(draft.collaborators) { collaborator in
				CollaboratorBadge(collaborator: collaborator, isSelected: target == .existing(collaborator.id)) {
					edit(collaborator)
				} onRemove: {
					remove(collaborator)
				}
				.popover(isPresented: isShown(.existing(collaborator.id)), arrowEdge: .bottom) {
					CollaboratorEditor(collaborator: $entry, isNew: false, onDone: finish) {
						remove(collaborator)
					}
				}
			}
			AddCollaboratorButton(
				connectedAgents: connectedAgents,
				currentCollaborators: draft.collaborators,
				onAddAgent: addConnected,
				onCustom: addNew
			)
			.popover(isPresented: isShown(.new), arrowEdge: .bottom) {
				CollaboratorEditor(collaborator: $entry, isNew: true, onDone: finish) {
					target = nil
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.vertical, 4)
		.onAppear {
			connections.refresh()
		}
	}

	private func addConnected(_ agent: SupportedAgent) {
		finish()
		draft.add(Collaborator(name: agent.defaultCollaboratorName))
	}

	private func addNew() {
		finish()
		entry = Collaborator()
		target = .new
	}

	private func edit(_ collaborator: Collaborator) {
		finish()
		// The badge may show what was entered before the line above took it over.
		entry = draft.collaborators.first { $0.id == collaborator.id } ?? collaborator
		target = .existing(collaborator.id)
	}

	private func remove(_ collaborator: Collaborator) {
		if target == .existing(collaborator.id) {
			target = nil
		}
		draft.remove(collaborator)
	}

	/// Closes the popover and takes over what's in it. Without a name, nothing changes.
	private func finish() {
		guard let finishedTarget = target else { return }
		target = nil
		guard !entry.name.isBlank else { return }
		switch finishedTarget {
			case .new:
				draft.add(entry)
			case .existing:
				draft.update(entry)
		}
	}

	private func isShown(_ popoverTarget: Target) -> Binding<Bool> {
		Binding {
			target == popoverTarget
		} set: { isShown in
			// A click outside the popover keeps what you've entered.
			if !isShown, target == popoverTarget {
				finish()
			}
		}
	}
}

/// Adds collaborators from earlier chats, and removes them from that list.
struct EarlierCollaboratorsMenu: View {
	/// Who's in the chat already.
	let currentCollaborators: [Collaborator]
	let onAdd: (Collaborator) -> Void
	private let earlierCollaborators = EarlierCollaborators.shared

	var body: some View {
		let earlier = earlierCollaborators.collaborators
		EllipsisMenu(size: 22, help: "Add or remove collaborators from earlier chats") {
			if earlier.isEmpty {
				Text("No Earlier Collaborators")
			} else {
				Section("Add from Earlier Chats") {
					ForEach(earlier) { collaborator in
						Button(collaborator.title) {
							onAdd(collaborator)
						}
						.disabled(currentCollaborators.contains { $0.hasSameTitle(as: collaborator) })
					}
				}
				Menu("Remove from This List") {
					ForEach(earlier) { collaborator in
						Button(collaborator.title) {
							earlierCollaborators.remove(collaborator)
						}
					}
				}
			}
		}
	}
}

private struct CollaboratorBadge: View {
	let collaborator: Collaborator
	let isSelected: Bool
	let onEdit: () -> Void
	let onRemove: () -> Void
	@State private var isHovering = false

	private var fill: Color {
		if isSelected { return Color.accentColor.opacity(0.18) }
		return Color.primary.opacity(isHovering ? 0.11 : 0.06)
	}

	var body: some View {
		let color = AgentColors.color(at: AgentColors.preferredPosition(for: collaborator.trimmedName))
		HStack(spacing: 3) {
			Button(action: onEdit) {
				HStack(spacing: 7) {
					AgentAvatar(name: collaborator.trimmedName, color: color, size: 22)
					Text(collaborator.trimmedName)
						.fontWeight(.medium)
						.lineLimit(1)
				}
				.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.help(collaborator.details)

			Button(action: onRemove) {
				Label("Remove \(collaborator.trimmedName)", systemImage: "xmark")
					.labelStyle(.iconOnly)
					.font(.system(size: 9, weight: .bold))
					.foregroundStyle(.secondary)
					.frame(width: 18, height: 18)
					.contentShape(.circle)
			}
			.buttonStyle(.plain)
			.hoverCircle(size: 18)
			.help("Remove this collaborator")
		}
		.padding(.leading, 5)
		.padding(.trailing, 6)
		.padding(.vertical, 4)
		.background(fill, in: .capsule)
		.overlay {
			Capsule().strokeBorder(isSelected ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.1))
		}
		.contentShape(.capsule)
		.onHover { isHovering = $0 }
		.animation(.easeOut(duration: 0.12), value: isHovering)
		.contextMenu {
			Button("Edit…", action: onEdit)
			Button("Copy Name and Details") {
				NSPasteboard.general.clearContents()
				NSPasteboard.general.setString(collaborator.details, forType: .string)
			}
			Divider()
			Button("Remove", role: .destructive, action: onRemove)
		}
	}
}

private struct AddCollaboratorButton: View {
	let connectedAgents: [SupportedAgent]
	let currentCollaborators: [Collaborator]
	let onAddAgent: (SupportedAgent) -> Void
	let onCustom: () -> Void

	var body: some View {
		if connectedAgents.isEmpty {
			Button(action: onCustom) {
				label
			}
			.buttonStyle(.plain)
			.background(Color.primary.opacity(0.06), in: .circle)
			.overlay {
				Circle().strokeBorder(Color.primary.opacity(0.1))
			}
			.hoverCircle(size: 30)
			.help("Add a collaborator")
		} else {
			Menu {
				Section("Connected Agents") {
					ForEach(connectedAgents) { agent in
						Button(agent.defaultCollaboratorName) {
							onAddAgent(agent)
						}
						.disabled(currentCollaborators.contains {
							$0.trimmedName.caseInsensitiveCompare(agent.defaultCollaboratorName) == .orderedSame
						})
					}
				}
				Divider()
				Button("Custom…", action: onCustom)
			} label: {
				label
			}
			.menuStyle(.button)
			.buttonStyle(.plain)
			.menuIndicator(.hidden)
			.background(Color.primary.opacity(0.06), in: .circle)
			.overlay {
				Circle().strokeBorder(Color.primary.opacity(0.1))
			}
			.hoverCircle(size: 30)
			.help("Add a collaborator")
		}
	}

	private var label: some View {
		Label("Add Collaborator", systemImage: "plus")
			.labelStyle(.iconOnly)
			.fontWeight(.medium)
			.frame(width: 30, height: 30)
			.contentShape(.circle)
	}
}

private struct CollaboratorEditor: View {
	@Binding var collaborator: Collaborator
	let isNew: Bool
	let onDone: () -> Void
	/// Removes the collaborator, or closes the popover when it hasn't been added yet.
	let onRemove: () -> Void

	private var problem: String? {
		collaborator.name.isBlank ? nil : UserIdentity.problem(withName: collaborator.name)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			CollaboratorFields(collaborator: $collaborator)
			if let problem {
				Text(problem)
					.font(.callout)
					.foregroundStyle(.red)
			}
			HStack {
				if isNew {
					Button("Cancel", role: .cancel, action: onRemove)
						.keyboardShortcut(.cancelAction)
				} else {
					Button("Remove", role: .destructive, action: onRemove)
				}
				Spacer()
				Button(isNew ? "Add" : "Done", action: onDone)
					.keyboardShortcut(.defaultAction)
					.disabled(collaborator.name.isBlank || problem != nil)
			}
		}
		.padding(18)
		.frame(width: 320)
	}
}
