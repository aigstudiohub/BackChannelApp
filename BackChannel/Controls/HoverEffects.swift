import SwiftUI

extension View {
	/// Gives an icon a round highlight while the pointer is over it.
	@ViewBuilder
	func hoverCircle(size: CGFloat = 26) -> some View {
		modifier(HoverCircle(size: size))
	}
}

private struct HoverCircle: ViewModifier {
	let size: CGFloat
	@State private var isHovering = false
	@Environment(\.isEnabled) private var isEnabled

	func body(content: Content) -> some View {
		content
			.frame(width: size, height: size)
			.background {
				Circle()
					.fill(Color.primary.opacity(isHovering && isEnabled ? 0.12 : 0))
			}
			.contentShape(.circle)
			.onHover { isHovering = $0 }
			.animation(.easeOut(duration: 0.12), value: isHovering)
	}
}

/// A small icon you can click anywhere inside its round highlight.
struct IconButton: View {
	let title: LocalizedStringKey
	let systemImage: String
	let help: LocalizedStringKey
	let action: () -> Void

	private static let size: CGFloat = 24

	var body: some View {
		Button(action: action) {
			Label(title, systemImage: systemImage)
				.labelStyle(.iconOnly)
				.frame(width: Self.size, height: Self.size)
				.contentShape(.circle)
		}
		.buttonStyle(.plain)
		.hoverCircle(size: Self.size)
		.help(help)
	}
}

/// The "…" menu. It has no background until the pointer is over it.
struct EllipsisMenu<Actions: View>: View {
	private let size: CGFloat
	private let help: LocalizedStringKey
	private let actions: () -> Actions

	init(size: CGFloat = 26, help: LocalizedStringKey, @ViewBuilder actions: @escaping () -> Actions) {
		self.size = size
		self.help = help
		self.actions = actions
	}

	var body: some View {
		Menu(content: actions) {
			// Only here, so that the commands in the menu keep their names.
			Label("More", systemImage: "ellipsis")
				.labelStyle(.iconOnly)
				.frame(width: size, height: size)
				.contentShape(.circle)
		}
		.menuStyle(.button)
		.buttonStyle(.plain)
		.menuIndicator(.hidden)
		.hoverCircle(size: size)
		.help(help)
	}
}

/// A panel you can click. Its edge and fill get stronger under the pointer.
struct CardButtonStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		Card(configuration: configuration)
	}

	private struct Card: View {
		let configuration: ButtonStyleConfiguration
		@State private var isHovering = false

		private var fillOpacity: Double {
			if configuration.isPressed { return 0.11 }
			return isHovering ? 0.08 : 0.045
		}

		var body: some View {
			configuration.label
				.background(Color.primary.opacity(fillOpacity), in: .rect(cornerRadius: 14))
				.overlay {
					RoundedRectangle(cornerRadius: 14)
						.strokeBorder(isHovering ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.09))
				}
				.contentShape(.rect(cornerRadius: 14))
				.onHover { isHovering = $0 }
				.animation(.easeOut(duration: 0.14), value: isHovering)
				.animation(.easeOut(duration: 0.1), value: configuration.isPressed)
		}
	}
}

/// An option in a list that you choose from.
struct OptionButtonStyle: ButtonStyle {
	let isChosen: Bool

	func makeBody(configuration: Configuration) -> some View {
		Option(configuration: configuration, isChosen: isChosen)
	}

	private struct Option: View {
		let configuration: ButtonStyleConfiguration
		let isChosen: Bool
		@State private var isHovering = false

		private var fill: Color {
			if isChosen { return Color.blue.opacity(0.14) }
			return Color.primary.opacity(isHovering ? 0.08 : 0.035)
		}

		var body: some View {
			configuration.label
				.padding(.horizontal, 10)
				.padding(.vertical, 8)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background(fill, in: .rect(cornerRadius: 8))
				.contentShape(.rect)
				.opacity(configuration.isPressed ? 0.75 : 1)
				.onHover { isHovering = $0 }
				.animation(.easeOut(duration: 0.12), value: isHovering)
		}
	}
}
