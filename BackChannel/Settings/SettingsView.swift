import AppKit
import SwiftUI

struct SettingsView: View {
	private let identity = UserIdentity.shared
	private let connections = AgentConnectionManager.shared
	@State private var name = UserIdentity.shared.name
	@FocusState private var isNameFocused: Bool
	@State private var settingsWindow: NSWindow?
	@State private var clickMonitor: Any?

	private var problem: String? {
		UserIdentity.problem(withName: name)
	}

	var body: some View {
		Form {
			Section {
				TextField("Your name", text: $name)
					.focused($isNameFocused)
					.onSubmit(commitName)
				if let problem {
					Text(problem)
						.font(.callout)
						.foregroundStyle(.red)
				}
			} footer: {
				Text("New chats start with this name. A chat you create in BackChannel keeps the name it was created with. In every other chat, your messages are posted under this name. Messages you posted under earlier names still appear as yours.")
					.font(.callout)
					.foregroundStyle(.secondary)
					.frame(maxWidth: .infinity, alignment: .leading)
			}

			Section {
				ForEach(SupportedAgent.allCases) { agent in
					AgentConnectionRow(agent: agent, connections: connections)
				}
				if let errorMessage = connections.errorMessage {
					Text(errorMessage)
						.font(.callout)
						.foregroundStyle(.red)
						.fixedSize(horizontal: false, vertical: true)
				}
			} header: {
				Text("Agents")
			} footer: {
				Text("Connected agents can join, post and wait in your BackChannel chats. New sessions pick up changes; open ones may need a restart. Disconnect before deleting BackChannel.")
					.font(.callout)
					.foregroundStyle(.secondary)
					.frame(maxWidth: .infinity, alignment: .leading)
			}
		}
		.formStyle(.grouped)
		.frame(width: 440)
		.fixedSize(horizontal: false, vertical: true)
		.background(WindowAttachment { attach(window: $0) })
		.onAppear {
			name = identity.name
			connections.refresh()
		}
		.onChange(of: isNameFocused) { _, isFocused in
			if !isFocused {
				save()
			}
		}
		.onDisappear {
			save()
			removeClickMonitor()
		}
		.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
			connections.refresh()
		}
	}

	private func commitName() {
		save()
		isNameFocused = false
		settingsWindow?.makeFirstResponder(nil)
	}

	private func save() {
		identity.rename(to: name)
	}

	private func attach(window: NSWindow) {
		guard settingsWindow !== window else { return }
		settingsWindow = window
		removeClickMonitor()
		clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak window] event in
			guard let window,
			      event.window === window,
			      let textView = window.firstResponder as? NSTextView
			else { return event }
			let editorRoot = (textView.delegate as? NSView) ?? textView
			let hitView = window.contentView?.hitTest(event.locationInWindow)
			if hitView?.isDescendant(of: editorRoot) != true {
				window.makeFirstResponder(nil)
			}
			return event
		}
	}

	private func removeClickMonitor() {
		if let clickMonitor {
			NSEvent.removeMonitor(clickMonitor)
			self.clickMonitor = nil
		}
	}
}

private struct AgentConnectionRow: View {
	let agent: SupportedAgent
	let connections: AgentConnectionManager
	@State private var isConfirmingConnect = false

	private var isConnected: Bool {
		connections.isConnected(agent)
	}

	private var isBusy: Bool {
		connections.isBusy(agent)
	}

	var body: some View {
		HStack(spacing: 12) {
			VStack(alignment: .leading, spacing: 2) {
				Text(agent.displayName)
				Text(isConnected ? "Connected" : "Not connected")
					.font(.callout)
					.foregroundStyle(isConnected ? .green : .secondary)
			}
			Spacer(minLength: 0)
			if isConnected {
				Button("Disconnect") {
					Task { await connections.disconnect(agent) }
				}
				.disabled(isBusy)
			} else {
				Button("Connect…") {
					isConfirmingConnect = true
				}
				.disabled(isBusy)
			}
		}
		.confirmationDialog(
			"Connect \(agent.displayName) to BackChannel?",
			isPresented: $isConfirmingConnect
		) {
			Button("Connect") {
				Task { await connections.connect(agent) }
			}
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("\(agent.connectDescription) New sessions pick up the change; open ones may need a restart.")
		}
	}
}

#Preview {
	SettingsView()
}
