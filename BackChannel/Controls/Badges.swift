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
		Image(nsImage: NSApplication.shared.applicationIconImage)
			.resizable()
			.scaledToFit()
			// macOS adds a transparent margin around an app icon; the visible icon fills 206 of 256 points.
			.frame(width: size * 256 / 206, height: size * 256 / 206)
			.frame(width: size, height: size)
			.accessibilityHidden(true)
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
