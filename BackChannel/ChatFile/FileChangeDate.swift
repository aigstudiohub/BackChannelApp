import Foundation

/// When a chat file last changed. The messages themselves have a time but no date.
nonisolated enum FileChangeDate {
	/// Leaves out files that are gone.
	@concurrent
	static func read(from urls: [URL]) async -> [URL: Date] {
		var dates: [URL: Date] = [:]
		for url in urls {
			let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
			dates[url] = attributes?[.modificationDate] as? Date
		}
		return dates
	}

	/// The whole date and the file's location, for a hover label.
	static func helpText(for url: URL, changeDate: Date?) -> String {
		guard let changeDate else { return url.abbreviatedPath }
		return "Last changed: \(MessageDate.fullLabel(for: changeDate))\n\(url.abbreviatedPath)"
	}

	/// The time for today, then "Yesterday", the weekday for the past week, and the date for anything older.
	static func shortLabel(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
		if calendar.isDate(date, inSameDayAs: now) {
			return date.formatted(date: .omitted, time: .shortened)
		}
		let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
		switch days {
			case 1:
				return String(localized: "Yesterday")
			case 2...6:
				return date.formatted(.dateTime.weekday(.wide))
			default:
				return calendar.isDate(date, equalTo: now, toGranularity: .year)
					? date.formatted(.dateTime.day().month(.abbreviated))
					: date.formatted(date: .numeric, time: .omitted)
		}
	}
}
