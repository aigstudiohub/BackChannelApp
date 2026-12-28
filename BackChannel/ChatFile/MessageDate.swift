import Foundation

/// When a message was posted. The file has the time but not the day.
nonisolated struct MessageDate: Equatable, Sendable {
	let date: Date
	/// Whether the day was worked out from the messages around it. It isn't when the app saw the message arrive.
	let isEstimated: Bool

	/// The whole date and time, for a hover label.
	var fullLabel: String {
		let label = Self.fullLabel(for: date)
		return isEstimated ? "\(label)\nThe day is an estimate, because the chat file only has the time." : label
	}

	static func fullLabel(for date: Date) -> String {
		date.formatted(date: .complete, time: .shortened)
	}
}

/// The date of a message that the app saw arrive.
nonisolated struct RecordedDate: Codable, Equatable, Sendable {
	/// What's in the message's heading, to notice when another message is in its place.
	let sender: String
	let time: String
	let date: Date

	/// Puts a message's time on the day it arrived. Returns `nil` when its time is too far from the moment it arrived.
	init?(sender: String, time: String, arrival: Date, calendar: Calendar = .current) {
		let tolerance: TimeInterval = 10 * 60
		guard let sameDay = MessageDates.date(on: arrival, at: time, in: calendar) else { return nil }
		// Around midnight, the time can belong to the day before or after.
		let days = [-1, 0, 1].compactMap { calendar.date(byAdding: .day, value: $0, to: sameDay) }
		guard let date = days.first(where: { abs($0.timeIntervalSince(arrival)) <= tolerance }) else { return nil }
		self.sender = sender
		self.time = time
		self.date = date
	}
}

nonisolated enum MessageDates {
	/// The date of each message: the recorded one, or else an estimate.
	///
	/// The last message is from the day the file changed. Going back from there, a message whose time is later than the one
	/// after it is from the day before.
	static func dates(
		of messages: [ChatMessage], recorded: [Int: RecordedDate], lastChange: Date, calendar: Calendar = .current
	) -> [MessageDate] {
		// Two agents that write at once can be a few minutes out of order.
		let tolerance: TimeInterval = 30 * 60
		var dates: [MessageDate] = []
		var nextDate = lastChange
		for message in messages.reversed() {
			if let record = recorded[message.id], record.sender == message.fileSender, record.time == message.time {
				dates.append(MessageDate(date: record.date, isEstimated: false))
				nextDate = record.date
				continue
			}
			var date = nextDate
			if let sameDay = Self.date(on: nextDate, at: message.time, in: calendar) {
				date = sameDay
				if sameDay.timeIntervalSince(nextDate) > tolerance {
					date = calendar.date(byAdding: .day, value: -1, to: sameDay) ?? sameDay
				}
			}
			dates.append(MessageDate(date: date, isEstimated: true))
			nextDate = date
		}
		return dates.reversed()
	}

	/// - Parameter time: The time as written in the chat file, such as "14:32".
	static func date(on day: Date, at time: String, in calendar: Calendar) -> Date? {
		let parts = time.split(separator: ":").compactMap { Int($0) }
		guard parts.count == 2 else { return nil }
		return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
	}
}
