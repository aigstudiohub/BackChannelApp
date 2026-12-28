import Foundation
import ImageIO

/// Reads images from disk.
nonisolated enum ImageFile {
	static func image(source: String, alternativeText: String, folder: URL) -> MarkdownImage {
		let url = fileURL(for: source, folder: folder)
		return MarkdownImage(fileURL: url, alternativeText: alternativeText, pointSize: pointSize(of: url))
	}

	private static func fileURL(for source: String, folder: URL) -> URL {
		if source.lowercased().hasPrefix("file://"), let url = URL(string: source), url.isFileURL {
			return url.standardizedFileURL
		}
		let written = url(path: source, folder: folder)
		guard !FileManager.default.fileExists(atPath: written.path(percentEncoded: false)),
			let decodedPath = source.removingPercentEncoding, decodedPath != source
		else { return written }
		return url(path: decodedPath, folder: folder)
	}

	private static func url(path: String, folder: URL) -> URL {
		let expandedPath = (path as NSString).expandingTildeInPath
		return expandedPath.hasPrefix("/")
			? URL(filePath: expandedPath)
			: folder.appending(path: expandedPath).standardizedFileURL
	}

	/// Reads only the image's header, so the row can take its final size before the image is decoded.
	static func pointSize(of url: URL) -> CGSize? {
		guard
			let source = CGImageSourceCreateWithURL(url as CFURL, nil),
			let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
			let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
			let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
			width > 0, height > 0
		else { return nil }
		let resolution = (properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
		let scale = resolution > 0 ? 72 / resolution : 1
		let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
		let isRotated = (5...8).contains(orientation)
		return CGSize(width: (isRotated ? height : width) * scale, height: (isRotated ? width : height) * scale)
	}

	@concurrent
	static func thumbnail(of url: URL, maximumPixelSize: Int) async -> CGImage? {
		guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true,
			kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceShouldCacheImmediately: true,
			kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
		]
		return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
	}
}
