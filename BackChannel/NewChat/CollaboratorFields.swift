import SwiftUI

/// The name, model, effort and role of a collaborator.
struct CollaboratorFields: View {
	@Binding var collaborator: Collaborator
	@FocusState private var focusedField: Field?

	private enum Field {
		case name, model, effort, role
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			field(.name, title: "Name", text: $collaborator.name, prompt: "Claude")
			field(.model, title: "Model & Version", isOptional: true, text: $collaborator.model, prompt: "Opus 4.6")
			field(.effort, title: "Effort", isOptional: true, text: $collaborator.effort, prompt: "High")
			field(.role, title: "Role", isOptional: true, text: $collaborator.role, prompt: "Code reviewer")
		}
		.textFieldStyle(.roundedBorder)
		.onAppear { focusedField = .name }
	}

	@ViewBuilder
	private func field(
		_ field: Field, title: LocalizedStringKey, isOptional: Bool = false, text: Binding<String>, prompt: LocalizedStringKey
	) -> some View {
		VStack(alignment: .leading, spacing: 5) {
			HStack(alignment: .firstTextBaseline) {
				Text(title)
					.font(.callout.weight(.medium))
				if isOptional {
					Spacer(minLength: 0)
					Text("Optional")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			}
			TextField(title, text: text, prompt: Text(prompt))
				.labelsHidden()
				.focused($focusedField, equals: field)
		}
	}
}
