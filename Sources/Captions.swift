import AppKit
import CoreImage
import CoreText

enum CaptionStyle: String, CaseIterable, Identifiable {
    case off = "Off", box = "Box", sunset = "Sunset", gold = "Gold", neon = "Neon", outline = "Outline"
    var id: String { rawValue }
}

/// One line of the transcript drawn for a 1080x1920 frame, already positioned.
struct Caption: Sendable {
    let start: Double
    let end: Double
    let image: CIImage

    /// The picture at `time`: it rises and fades in over the first 0.18 s.
    func image(at time: Double) -> CIImage {
        let progress = min(max((time - start) / 0.18, 0), 1)
        guard progress < 1 else { return image }
        let eased = 1 - pow(1 - progress, 3)
        return image
            .transformed(by: .init(translationX: 0, y: -40 * (1 - eased)))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: eased),
            ])
    }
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
            text1 = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: NSColor.white, .paragraphStyle: paragraph,
            ])
            fitted = CTFramesetterSuggestFrameSizeWithConstraints(
                CTFramesetterCreateWithAttributedString(text1), CFRange(), nil,
                CGSize(width: width - padding * 2, height: .greatestFiniteMagnitude), nil)
            size -= 4
        } while fitted.height > (size + 4) * 5.2 && size >= 36

        let textSize = CGSize(width: ceil(fitted.width) + 2, height: ceil(fitted.height) + 4)
        // Extra room around the text for panels, shadows and glows.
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

        func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }
        func gradient(_ colors: [UInt32], from: CGPoint, to: CGPoint) {
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                            colors: colors.map { color($0) } as CFArray, locations: nil)
            else { return }
            context.drawLinearGradient(gradient, start: from, end: to,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        func outline(_ strokeWidth: CGFloat, _ strokeColor: NSColor) {
            let stroke = NSMutableAttributedString(attributedString: text1)
            stroke.addAttributes([.strokeColor: strokeColor, .strokeWidth: strokeWidth],
                                 range: NSRange(location: 0, length: stroke.length))
            context.setLineJoin(.round)
            draw(stroke)
        }
        let panel = textRect.insetBy(dx: -padding, dy: -24)
        let panelPath = CGPath(roundedRect: panel, cornerWidth: 36, cornerHeight: 36, transform: nil)

        switch style {
        case .off:
            return nil
        case .box:
            context.setFillColor(color(0x0D0D12, 0.78))
            context.addPath(panelPath)
            context.fillPath()
            draw(text1)
        case .sunset:
            // A violet-to-orange pill that floats over a soft shadow.
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -8), blur: 14, color: color(0, 0.5))
            context.setFillColor(color(0x7B2FF7))
            context.addPath(panelPath)
            context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(panelPath)
            context.clip()
            gradient([0x7B2FF7, 0xF72585, 0xFF8A00], from: CGPoint(x: panel.minX, y: panel.maxY),
                     to: CGPoint(x: panel.maxX, y: panel.minY))
            context.restoreGState()
            draw(text1)
        case .gold:
            // A dark rim, then the letters filled with a metallic gradient.
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -8), blur: 14, color: color(0, 0.9))
            outline(12, NSColor(srgbRed: 0.22, green: 0.12, blue: 0, alpha: 1))
            context.restoreGState()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(text1)
            context.setBlendMode(.sourceIn)
            gradient([0xFFF6C2, 0xFFD23F, 0xE08A00], from: CGPoint(x: 0, y: textRect.maxY),
                     to: CGPoint(x: 0, y: textRect.minY))
            context.endTransparencyLayer()
        case .neon:
            context.saveGState()
            context.setShadow(offset: .zero, blur: 12, color: color(0, 1))
            outline(10, NSColor(srgbRed: 0, green: 0.12, blue: 0.2, alpha: 1))
            context.setShadow(offset: .zero, blur: 34, color: color(0x00E5FF))
            draw(text1)
            draw(text1)
            context.restoreGState()
        case .outline:
            // A wide black stroke first, then the fill on top of it.
            outline(16, .black)
            draw(text1)
        }

        guard let cgImage = context.makeImage() else { return nil }
        // The top sits just below a fitted 16:9 frame, so long lines grow downwards
        // and do not cover the picture.
        return CIImage(cgImage: cgImage).transformed(by: .init(
            translationX: (VerticalExport.size.width - canvas.width) / 2, y: 636 - canvas.height))
    }
}
