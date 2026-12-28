import AppKit
import SwiftUI

/// An agent's initial on its color.
struct AgentAvatar: View {
	let name: String
	let color: Color
	var size: CGFloat = 26

	var body: some View {
		Circle()
			.fill(color.gradient)
			.frame(width: size, height: size)
			.overlay {
				Text(name.prefix(1).uppercased())
					.font(.system(size: size * 0.48, weight: .bold, design: .rounded))
					.foregroundStyle(.white)
			}
			.accessibilityHidden(true)
	}
}

/// The app's mark, matching its app icon.
struct AppMark: View {
	var size: CGFloat = 64

	var body: some View {
		if let icon = Bundle.main.image(forResource: "AppIcon") ?? NSApplication.shared.applicationIconImage {
			let cornerRadius = size * 0.225
			Image(nsImage: icon)
				.resizable()
				.interpolation(.high)
				.scaledToFit()
				.frame(width: size, height: size)
				.clipShape(.rect(cornerRadius: cornerRadius))
				.overlay {
					RoundedRectangle(cornerRadius: cornerRadius)
						.strokeBorder(.white.opacity(0.12))
				}
				.shadow(color: .black.opacity(0.18), radius: size * 0.08, y: size * 0.04)
				.accessibilityHidden(true)
		}
	}
}

/// Marks a chat that you've stopped watching.
struct NotWatchedIcon: View {
	var body: some View {
		Image(systemName: "eye.slash")
			.font(.caption)
			.foregroundStyle(.secondary)
			.help("You’ve stopped watching this chat")
			.accessibilityLabel("Not watched")
	}
}
