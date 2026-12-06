import ImageIO
import UIKit
import PocketPeekCore

struct ScanDraft: Codable {
    var image: Data
    var result: ScanResult?
}

/// ImageIO downsamples before decoding, applies EXIF orientation, and strips location metadata.
func prepareReceiptImage(_ data: Data) throws -> Data {
    try Task.checkCancellation()
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 2000,
        kCGImageSourceCreateThumbnailWithTransform: true
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { throw APIError.invalidResponse }
    let oriented = UIImage(cgImage: image)
    for quality in [0.9, 0.8, 0.7, 0.6] {
        try Task.checkCancellation()
        if let jpeg = oriented.jpegData(compressionQuality: quality), jpeg.count <= 3 * 1024 * 1024 { return jpeg }
    }
    throw ScanImageError.tooLarge
}
private enum ScanImageError: LocalizedError {
    case tooLarge

    var errorDescription: String? { "This photo is too large. Crop it to one receipt and try again." }
}
