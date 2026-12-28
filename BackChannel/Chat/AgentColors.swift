import Foundation
import SwiftUI

/// Gives each agent a color that comes from its name, so that it looks the same in every chat.
enum AgentColors {
	/// Blue is missing on purpose. It belongs to the user's messages.
	static let palette: [Color] = [.orange, .purple, .green, .pink, .teal, .brown, .red, .mint]

	static func color(at index: Int) -> Color {
		palette[index % palette.count]
	}

	/// A palette position for every name. When two names want the same color, the later one gets the next free color.
	static func assign(to names: [String]) -> [String: Int] {
		var positions: [String: Int] = [:]
		var takenPositions: Set<Int> = []
		for name in names where positions[name] == nil {
			let preferredPosition = Self.preferredPosition(for: name)
			let position = (0..<palette.count).lazy
				.map { (preferredPosition + $0) % palette.count }
				.first { !takenPositions.contains($0) } ?? preferredPosition
			positions[name] = position
			takenPositions.insert(position)
		}
		return positions
	}

	/// Swift's own hash values change with every launch, so this uses FNV-1a.
	static func preferredPosition(for name: String) -> Int {
		let hash = name.lowercased().utf8.reduce(UInt64(0xCBF2_9CE4_8422_2325)) { partialHash, byte in
			(partialHash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
		}
		return Int(hash % UInt64(palette.count))
	}
}
