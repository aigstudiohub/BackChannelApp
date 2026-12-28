import Foundation

/// A line that starts a message, such as `### Claude, 14:30`.
///
/// Accepts what `watch.sh` accepts: `^### [^,]+, [0-9][0-9]?:[0-9][0-9]`.
nonisolated struct MessageHeading: Hashable, Sendable {
	let sender: String
	/// The time exactly as written.
	let time: String
	/// Anything after the time. It belongs to the message, so it's never dropped.
	let trailingText: String

	init?(_ line: some StringProtocol) {
		guard line.hasPrefix("### ") else { return nil }
		let content = line.dropFirst(4)
		guard let comma = content.firstIndex(of: ",") else { return nil }
		let name = content[..<comma].trimmingCharacters(in: .whitespaces)
		guard !name.isEmpty else { return nil }

		let afterComma = content[content.index(after: comma)...]
		guard afterComma.first == " " else { return nil }
		let clock = afterComma.dropFirst()
		let hour = clock.prefix(while: Self.isDigit)
		guard (1...2).contains(hour.count) else { return nil }
		let afterHour = clock.dropFirst(hour.count)
		guard afterHour.first == ":" else { return nil }
		let minute = afterHour.dropFirst().prefix(2)
		guard minute.count == 2, minute.allSatisfy(Self.isDigit) else { return nil }

		sender = name
		time = "\(hour):\(minute)"
		trailingText = afterHour.dropFirst(3).trimmingCharacters(in: .whitespaces)
	}

	private static func isDigit(_ character: Character) -> Bool {
		("0"..."9").contains(character)
	}

	static func line(sender: String, time: String) -> String {
		"### \(sender), \(time)"
	}
}
