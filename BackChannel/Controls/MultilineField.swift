import SwiftUI

/// A labeled box for several lines of text.
struct MultilineField: View {
	let title: String
	@Binding var text: String
	let height: CGFloat

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			Text(title)
			TextEditor(text: $text)
				.font(.body)
				.scrollContentBackground(.hidden)
				.padding(6)
				.frame(height: height)
				.background(.background, in: .rect(cornerRadius: 6))
				.overlay {
					RoundedRectangle(cornerRadius: 6).strokeBorder(.separator)
				}
				.accessibilityLabel(title)
		}
	}
}
