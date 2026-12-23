import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Снимок, готовый к отправке: длинная сторона до 2000 px, JPEG 0.85 (ТЗ, раздел 7).
public struct LessonPage: Sendable {
    public var jpeg: Data
    public var width: Int
    public var height: Int
    /// Дата съёмки из самого фото.
    public var date: Date?

    public init?(photo: Data) {
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.longSide(w, h),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = Self.encode(image) else { return nil }
        self.jpeg = jpeg
        width = image.width
        height = image.height
        let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any]
        date = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String).flatMap {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy:MM:dd HH:mm:ss"
            return format.date(from: $0)
        }
    }

    /// Больше 4784 клеток 28×28 сервер уменьшает сам, и координаты строк съезжают.
    static func longSide(_ w: Int, _ h: Int) -> Int {
        let long = max(w, h)
        var side = min(long, 2000)
        func cells(_ side: Int) -> Int {
            let scale = Double(side) / Double(long)
            return Int((Double(w) * scale / 28).rounded(.up)) * Int((Double(h) * scale / 28).rounded(.up))
        }
        while cells(side) > 4700 { side -= 20 }
        return side
    }

    /// Вырезка строки. nil: координат нет или они явно неверны.
    public static func crop(_ jpeg: Data, box: [Double]) -> Data? {
        guard box.count == 4, let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let (w, h) = (Double(image.width), Double(image.height))
        guard box[0] >= -5, box[1] >= -5, box[2] <= w + 5, box[3] <= h + 5,
              box[2] - box[0] >= 20, box[3] - box[1] >= 10, box[3] - box[1] <= h * 0.4 else { return nil }
        let rect = CGRect(x: box[0], y: box[1], width: box[2] - box[0], height: box[3] - box[1])
            .insetBy(dx: -w * 0.02, dy: -max(8, (box[3] - box[1]) * 0.25))
            .intersection(CGRect(x: 0, y: 0, width: w, height: h)).integral
        return image.cropping(to: rect).flatMap(encode)
    }

    private static func encode(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}
