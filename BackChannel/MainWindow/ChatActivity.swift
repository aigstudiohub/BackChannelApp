import Foundation
import Observation

/// When each chat file last changed. Lists of chats are in this order, so opening a chat doesn't move it.
@Observable
final class ChatActivity {
	static let shared = ChatActivity()

	private(set) var dates: [URL: Date] = [:]

	/// Reads the dates of these files, and forgets all others.
	func refresh(_ urls: [URL]) async {
		let newDates = await FileChangeDate.read(from: urls)
		guard !Task.isCancelled, newDates != dates else { return }
		dates = newDates
	}

	/// Newest activity first. Files without a date come last, in the order they were in.
	func sorted<Element>(_ elements: [Element], by url: (Element) -> URL) -> [Element] {
		var entries: [Entry<Element>] = []
		for (offset, element) in elements.enumerated() {
			let date = dates[url(element)] ?? Date.distantPast
			entries.append(Entry(element: element, offset: offset, date: date))
		}
		entries.sort { first, second in
			if first.date == second.date {
				return first.offset < second.offset
			}
			return first.date > second.date
		}
		return entries.map { $0.element }
	}

	private struct Entry<Element> {
		let element: Element
		let offset: Int
		let date: Date
	}
}
