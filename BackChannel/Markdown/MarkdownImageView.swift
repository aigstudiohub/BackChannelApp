import AppKit
import QuickLook
import SwiftUI

/// An image from a message, at a size that's known before the image is read.
struct MarkdownImageView: View {
	let image: MarkdownImage
	@State private var previewedFile: URL?

	private static let maximumSize = CGSize(width: 520, height: 380)

	var body: some View {
		if let pointSize = image.pointSize {
			let size = Self.fittedSize(pointSize)
			Button {
				previewedFile = image.fileURL
			} label: {
				ThumbnailView(file: image.fileURL, size: size)
					.clipShape(.rect(cornerRadius: 8))
					.overlay {
						RoundedRectangle(cornerRadius: 8).strokeBorder(.separator)
					}
			}
			.buttonStyle(.plain)
			.accessibilityLabel(image.alternativeText.isEmpty ? "Image" : image.alternativeText)
			.quickLookPreview($previewedFile)
		} else {
			Label {
				Text("The image can’t be found: \(image.fileURL.abbreviatedPath)")
					.textSelection(.enabled)
			} icon: {
				Image(systemName: "photo.badge.exclamationmark")
			}
			.foregroundStyle(.secondary)
		}
	}

	private static func fittedSize(_ size: CGSize) -> CGSize {
		let scale = min(1, maximumSize.width / size.width, maximumSize.height / size.height)
		return CGSize(width: max(size.width * scale, 1), height: max(size.height * scale, 1))
	}
}

/// Draws a small version of an image file, read off the main thread and kept while there's memory for it.
struct ThumbnailView: View {
	let file: URL
	let size: CGSize
	@State private var thumbnail: CGImage?
	@Environment(\.displayScale) private var displayScale

	private static let cache = NSCache<NSString, CGImage>()

	private var cacheKey: NSString {
		"\(file.path(percentEncoded: false))|\(Int(size.width))x\(Int(size.height))@\(displayScale)" as NSString
	}

	var body: some View {
		ZStack {
			if let thumbnail = thumbnail ?? Self.cache.object(forKey: cacheKey) {
				Image(decorative: thumbnail, scale: 1)
					.resizable()
					.aspectRatio(contentMode: .fill)
			} else {
				Rectangle().fill(.quaternary)
			}
		}
		.frame(width: size.width, height: size.height)
		.clipped()
		.task(id: file) {
			if let cachedThumbnail = Self.cache.object(forKey: cacheKey) {
				thumbnail = cachedThumbnail
				return
			}
			let pixelSize = Int(max(size.width, size.height) * displayScale)
			guard let loadedThumbnail = await ImageFile.thumbnail(of: file, maximumPixelSize: pixelSize) else { return }
			Self.cache.setObject(loadedThumbnail, forKey: cacheKey)
			thumbnail = loadedThumbnail
		}
	}
}
