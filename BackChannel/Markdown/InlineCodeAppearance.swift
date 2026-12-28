import Foundation
import SwiftUI

/// Kept apart from the parser, because SwiftUI and swift-markdown both have types named Text, Image and Link.
nonisolated enum InlineCodeAppearance {
	static func apply(to text: inout AttributedString) {
		text.backgroundColor = Color.primary.opacity(0.08)
	}
}
