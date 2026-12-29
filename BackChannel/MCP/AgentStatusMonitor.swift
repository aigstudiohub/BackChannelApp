import AppKit
import Darwin
import Foundation
import Observation

/// Watches `~/Library/Application Support/Backchannel/status/` and active helper PIDs so the Collaborators pane
/// reflects live "Waiting for messages" and "Connected" states and clears them immediately if an agent quits or crashes.
@Observable
final class AgentStatusMonitor {
	static let shared = AgentStatusMonitor()

	private(set) var statuses: [AgentStatus] = []

	@ObservationIgnored private var directoryWatch: Watch?
	@ObservationIgnored private var fileWatches: [String: Watch] = [:]
	@ObservationIgnored private var processWatches: [Int32: any DispatchSourceProcess] = [:]
	@ObservationIgnored private var isStarted = false

	private struct Watch {
		let source: any DispatchSourceFileSystemObject
		let descriptor: Int32
		let identity: FileIdentity
	}

	private init() {}

	func start() {
		guard !isStarted else { return }
		isStarted = true
		try? BackchannelSupport.ensureDirectoriesExist()
		watchDirectory()
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(applicationDidBecomeActive),
			name: NSApplication.didBecomeActiveNotification,
			object: nil
		)
		refresh()
	}

	func hasConnectedAgents(in chat: Chat) -> Bool {
		let chatPath = chat.url.canonicalFileURL.path(percentEncoded: false)
		return statuses.contains { $0.chatPath == chatPath }
	}

	func state(for collaborator: Collaborator, in chat: Chat) -> AgentStatus.State? {
		let chatPath = chat.url.canonicalFileURL.path(percentEncoded: false)
		let matching = statuses.filter { status in
			guard status.chatPath == chatPath else { return false }
			if collaborator.isNamed(status.agentName) { return true }
			return collaborator.earlierNames.contains { $0.caseInsensitiveCompare(status.agentName) == .orderedSame }
		}
		if matching.contains(where: { $0.state == .working }) {
			return .working
		}
		if matching.contains(where: { $0.state == .waiting }) {
			return .waiting
		}
		if matching.contains(where: { $0.state == .connected }) {
			return .connected
		}
		return nil
	}

	func workingAgentNames(in chat: Chat) -> [String] {
		let chatPath = chat.url.canonicalFileURL.path(percentEncoded: false)
		let workingStatuses = statuses.filter { $0.chatPath == chatPath && $0.state == .working }
		guard !workingStatuses.isEmpty else { return [] }

		let collaborators = chat.allCollaborators
		var seen: Set<String> = []
		var orderedNames: [String] = []

		for collaborator in collaborators {
			let isWorking = workingStatuses.contains { status in
				collaborator.isNamed(status.agentName) || collaborator.earlierNames.contains {
					$0.caseInsensitiveCompare(status.agentName) == .orderedSame
				}
			}
			if isWorking, seen.insert(collaborator.chatName.lowercased()).inserted {
				orderedNames.append(collaborator.chatName)
			}
		}

		let extraNames = workingStatuses
			.map(\.agentName)
			.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
		for name in extraNames {
			let matchedExisting = collaborators.contains { collaborator in
				collaborator.isNamed(name) || collaborator.earlierNames.contains {
					$0.caseInsensitiveCompare(name) == .orderedSame
				}
			}
			if !matchedExisting, seen.insert(name.lowercased()).inserted {
				orderedNames.append(name)
			}
		}

		return orderedNames
	}

	func refresh() {
		let live = AgentStatusIO.readLiveStatuses(cleanupStale: true)
		if statuses != live {
			statuses = live
		}
		for chat in OpenChats.shared.chats {
			applyReportedDetails(to: chat, from: live)
		}
		updateFileWatches()
		updateProcessWatches(for: live)
	}

	func applyReportedDetails(to chat: Chat) {
		applyReportedDetails(to: chat, from: statuses)
	}

	private func applyReportedDetails(to chat: Chat, from live: [AgentStatus]) {
		let chatPath = chat.url.canonicalFileURL.path(percentEncoded: false)
		for status in live where status.chatPath == chatPath {
			chat.applyReportedDetails(for: status.agentName, model: status.model, effort: status.effort)
		}
	}

	@objc private func applicationDidBecomeActive(_ notification: Notification) {
		refresh()
	}

	private func watchDirectory() {
		directoryWatch?.source.cancel()
		directoryWatch = makeFileWatch(path: BackchannelSupport.statusDirectoryURL.path(percentEncoded: false)) { [weak self] in
			self?.refresh()
		}
	}

	private func updateFileWatches() {
		let directory = BackchannelSupport.statusDirectoryURL
		let urls = (try? FileManager.default.contentsOfDirectory(
			at: directory,
			includingPropertiesForKeys: nil,
			options: [.skipsHiddenFiles]
		))?.filter { $0.pathExtension == "json" } ?? []

		let currentPaths = Set(urls.map { $0.path(percentEncoded: false) })

		for (path, watch) in fileWatches where !currentPaths.contains(path) {
			watch.source.cancel()
			fileWatches[path] = nil
		}

		for path in currentPaths {
			if let existing = fileWatches[path], existing.identity == FileIdentity(path: path) {
				continue
			}
			fileWatches[path]?.source.cancel()
			fileWatches[path] = makeFileWatch(path: path) { [weak self] in
				self?.refresh()
			}
		}
	}

	private func updateProcessWatches(for live: [AgentStatus]) {
		let livePIDs = Set(live.map(\.pid))
		for (pid, source) in processWatches where !livePIDs.contains(pid) {
			source.cancel()
			processWatches[pid] = nil
		}
		for pid in livePIDs where processWatches[pid] == nil {
			let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
			source.setEventHandler { [weak self] in
				self?.processWatches[pid]?.cancel()
				self?.processWatches[pid] = nil
				self?.refresh()
			}
			source.activate()
			processWatches[pid] = source
		}
	}

	private func makeFileWatch(path: String, onEvent: @escaping () -> Void) -> Watch? {
		let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
		guard descriptor >= 0 else { return nil }
		guard let identity = FileIdentity(descriptor: descriptor) else {
			close(descriptor)
			return nil
		}
		let source = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: descriptor,
			eventMask: [.write, .extend, .attrib, .delete, .rename, .revoke, .link],
			queue: .main
		)
		source.setEventHandler(handler: onEvent)
		source.setCancelHandler {
			close(descriptor)
		}
		source.activate()
		return Watch(source: source, descriptor: descriptor, identity: identity)
	}
}
