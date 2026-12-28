import Foundation
import Observation

/// The name you post under, and every name you've posted under before.
@Observable
final class UserIdentity {
	static let shared = UserIdentity()
	static let defaultName = "User"

	private(set) var name: String
	private(set) var earlierNames: [String]

	@ObservationIgnored private let defaults: UserDefaults
	private static let nameKey = "userName"
	private static let earlierNamesKey = "earlierUserNames"

	init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		name = defaults.string(forKey: Self.nameKey) ?? Self.defaultName
		earlierNames = defaults.stringArray(forKey: Self.earlierNamesKey) ?? []
	}

	func rename(to newName: String) {
		let newName = newName.trimmingCharacters(in: .whitespaces)
		guard newName != name, Self.problem(withName: newName) == nil else { return }
		if !earlierNames.contains(name) {
			earlierNames.append(name)
		}
		name = newName
		defaults.set(name, forKey: Self.nameKey)
		defaults.set(earlierNames, forKey: Self.earlierNamesKey)
		ChatRegistryStore.shared.sync()
	}

	/// Every name whose messages are yours, in lowercase.
	var allNames: Set<String> {
		Set(([name, Self.defaultName] + earlierNames).map { $0.lowercased() })
	}

	func isUser(_ sender: String) -> Bool {
		([name, Self.defaultName] + earlierNames).contains { $0.caseInsensitiveCompare(sender) == .orderedSame }
	}

	/// Why a name can't be used in a message heading, or `nil` when it can.
	static func problem(withName name: String) -> String? {
		if name.isBlank {
			"Enter a name."
		} else if name.contains(",") {
			"A name can’t contain a comma."
		} else if name.contains(where: \.isNewline) {
			"A name can’t contain a line break."
		} else {
			nil
		}
	}
}
