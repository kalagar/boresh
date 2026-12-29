import AppKit
import CoreImage
import CoreText

enum CaptionStyle: String, CaseIterable, Identifiable {
    case off = "Off", box = "Box", gold = "Gold", outline = "Outline"
    var id: String { rawValue }
}

/// One line of the transcript drawn for a 1080x1920 frame, already positioned.
struct Caption: Sendable {
    let start: Double
    let end: Double
    let image: CIImage
}

@MainActor
enum Captions {
    /// Installed font families that can write Persian.
    static let fontFamilies: [String] = NSFontManager.shared.availableFontFamilies.filter { family in
        guard !family.hasPrefix("."),
              let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12)
        else { return false }
        return "پچژگ".unicodeScalars.allSatisfy { font.coveredCharacterSet.contains($0) }
    }

    static var defaultFamily: String {
        fontFamilies.contains("Vazirmatn") ? "Vazirmatn" : fontFamilies.first ?? "Helvetica"
    }

    /// The cues heard between `start` and `end`, drawn in the chosen style.
    static func make(_ cues: [Cue], from start: Double, to end: Double,
                     style: CaptionStyle, family: String) -> [Caption] {
        guard style != .off else { return [] }
        return cues.compactMap { cue in
            // A long silence should not leave the last line on screen.
            let cueEnd = min(cue.end, cue.start + 7)
            // "-->" marks an SRT timing line, which is not speech.
            guard cueEnd > start, cue.start < end, !cue.text.hasPrefix("-->"),
                  let image = image(cue.text, style: style, family: family) else { return nil }
            return Caption(start: cue.start, end: cueEnd, image: image)
        }
    }

    static func image(_ text: String, style: CaptionStyle, family: String) -> CIImage? {
        let width: CGFloat = 940, padding: CGFloat = 40
        let persian = text.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.baseWritingDirection = persian ? .rightToLeft : .leftToRight
        paragraph.lineSpacing = 6

        var size: CGFloat = 68
        var text1 = NSAttributedString()
        var fitted = CGSize.zero
        // Shrink long lines until they take at most about three rows.
        repeat {
            let font = NSFontManager.shared.font(withFamily: family, traits: .boldFontMask, weight: 9, size: size)
                ?? .boldSystemFont(ofSize: size)
            let color = style == .gold ? NSColor(srgbRed: 1, green: 0.82, blue: 0.25, alpha: 1) : .white
            text1 = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: color, .paragraphStyle: paragraph,
            ])
            fitted = CTFramesetterSuggestFrameSizeWithConstraints(
                CTFramesetterCreateWithAttributedString(text1), CFRange(), nil,
                CGSize(width: width - padding * 2, height: .greatestFiniteMagnitude), nil)
            size -= 4
        } while fitted.height > (size + 4) * 5.2 && size >= 36

        let textSize = CGSize(width: ceil(fitted.width) + 2, height: ceil(fitted.height) + 4)
        let canvas = CGSize(width: width, height: textSize.height + padding * 2)
        guard let context = CGContext(
            data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let textRect = CGRect(x: (canvas.width - textSize.width) / 2, y: padding,
                              width: textSize.width, height: textSize.height)

        func draw(_ string: NSAttributedString) {
            let frame = CTFramesetterCreateFrame(
                CTFramesetterCreateWithAttributedString(string), CFRange(),
                CGPath(rect: textRect, transform: nil), nil)
            CTFrameDraw(frame, context)
        }

        switch style {
        case .off:
            return nil
        case .box:
            context.setFillColor(CGColor(srgbRed: 0.05, green: 0.05, blue: 0.07, alpha: 0.78))
            context.addPath(CGPath(roundedRect: textRect.insetBy(dx: -padding, dy: -24),
                                   cornerWidth: 32, cornerHeight: 32, transform: nil))
            context.fillPath()
        case .gold:
            context.setShadow(offset: CGSize(width: 0, height: -6), blur: 18,
                              color: CGColor(gray: 0, alpha: 0.95))
        case .outline:
            // A wide black stroke first, then the fill on top of it.
            let stroke = NSMutableAttributedString(attributedString: text1)
            stroke.addAttributes([.strokeColor: NSColor.black, .strokeWidth: 16],
                                 range: NSRange(location: 0, length: stroke.length))
            context.setLineJoin(.round)
            draw(stroke)
        }
        draw(text1)

        guard let cgImage = context.makeImage() else { return nil }
        // The top sits just below a fitted 16:9 frame, so long lines grow downwards
        // and do not cover the picture.
        return CIImage(cgImage: cgImage).transformed(by: .init(
            translationX: (VerticalExport.size.width - canvas.width) / 2, y: 636 - canvas.height))
    }
}
