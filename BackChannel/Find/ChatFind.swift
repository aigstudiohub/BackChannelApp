import Foundation
import Observation
import SwiftUI

/// What you're looking for in one chat, and the messages that have it.
@Observable
final class ChatFind {
	private(set) var isShown = false
	var query = ""
	/// The messages that match, from top to bottom.
	private(set) var matchIDs: [Int] = []
	private(set) var currentID: Int?
	/// The query that the matches are for.
	private(set) var matchedQuery = ""
	/// Goes up each time the list should scroll to the current match.
	private(set) var scrollCount = 0
	/// Goes up each time the find field should take the insertion point.
	private(set) var focusCount = 0

	func show() {
		isShown = true
		focusCount += 1
	}

	func hide() {
		isShown = false
		setMatches([], for: "")
	}

	/// Finds the query in the messages. A new query starts at the newest match, because that's where you usually are.
	func update(with messages: [ChatMessage]) async {
		let query = self.query
		let newMatchIDs = query.isBlank ? [] : await FindMatcher.messageIDs(matching: query, in: messages)
		guard !Task.isCancelled, isShown else { return }
		setMatches(newMatchIDs, for: query)
	}

	/// Goes to the next match, or the one before, and starts over at the end.
	func move(by offset: Int) {
		guard !matchIDs.isEmpty else { return }
		let index = currentID.flatMap { matchIDs.firstIndex(of: $0) } ?? 0
		currentID = matchIDs[(index + offset + matchIDs.count) % matchIDs.count]
		scrollCount += 1
	}

	func highlight(for messageID: Int) -> FindHighlight? {
		guard matchIDs.contains(messageID) else { return nil }
		return FindHighlight(query: matchedQuery, isCurrent: messageID == currentID)
	}

	private func setMatches(_ newMatchIDs: [Int], for query: String) {
		let isNewQuery = query != matchedQuery
		matchedQuery = query
		if matchIDs != newMatchIDs {
			matchIDs = newMatchIDs
		}
		var isCurrentGone = true
		if let currentID {
			isCurrentGone = !newMatchIDs.contains(currentID)
		}
		if isNewQuery || isCurrentGone {
			currentID = newMatchIDs.last
			if currentID != nil {
				scrollCount += 1
			}
		}
	}
}

nonisolated enum FindMatcher {
	static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

	/// Looks in the text as it's shown, without the Markdown.
	@concurrent
	static func messageIDs(matching query: String, in messages: [ChatMessage]) async -> [Int] {
		messages
			.filter { $0.blocks.plainText.range(of: query, options: options) != nil }
			.map(\.id)
	}
}

/// The text to mark in a message.
nonisolated struct FindHighlight: Equatable, Sendable {
	let query: String
	let isCurrent: Bool
}

extension EnvironmentValues {
	@Entry var findHighlight: FindHighlight?
}

nonisolated extension AttributedString {
	/// Marks every place that matches, more strongly in the message you're at.
	func marking(_ highlight: FindHighlight?) -> AttributedString {
		guard let highlight, !highlight.query.isEmpty else { return self }
		var text = self
		var position = startIndex
		while position < endIndex, let range = self[position...].range(of: highlight.query, options: FindMatcher.options) {
			guard range.upperBound > position else { break }
			text[range].backgroundColor = highlight.isCurrent ? Color.orange : Color.yellow
			text[range].foregroundColor = Color.black
			position = range.upperBound
		}
		return text
	}
}
