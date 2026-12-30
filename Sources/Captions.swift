import AppKit
import CoreImage
import CoreText

enum CaptionStyle: String, CaseIterable, Identifiable {
    case off = "Off"
    case obsidian = "Obsidian Gold"
    // The six from the Stitch board "Boresh caption styles".
    case block = "Color Block", twoTone = "Two-Tone", glass = "Frosted Glass",
         marker = "Marker", layered = "3D Shadow", accent = "Accent Bar"
    case box = "Box", sunset = "Sunset", gold = "Gold", neon = "Neon", outline = "Outline"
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
                     style: CaptionStyle, family: String, offsets: [Double: CGSize] = [:]) -> [Caption] {
        guard style != .off else { return [] }
        return cues.compactMap { cue in
            // A long silence should not leave the last line on screen.
            let cueEnd = min(cue.end, cue.start + 7)
            // "-->" marks an SRT timing line, which is not speech.
            guard cueEnd > start, cue.start < end, !cue.text.hasPrefix("-->"),
                  let image = image(cue.text, style: style, family: family, offset: offsets[cue.start] ?? .zero) else { return nil }
            return Caption(start: cue.start, end: cueEnd, image: image)
        }
    }

    /// The word a style makes stand out.
    /// ponytail: the longest word; let Codex name keywords if this picks badly.
    static func keyword(in text: String) -> NSRange? {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation && $0 != "\u{200C}" })
        guard let longest = words.max(by: { $0.count < $1.count }) else { return nil }
        return NSRange(longest.startIndex..<longest.endIndex, in: text)
    }

    /// Where the attributed `keyword` characters landed, one rect per row.
    private static func keywordRects(_ frame: CTFrame, origin: CGPoint) -> [CGRect] {
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(), &origins)
        return zip(lines, origins).compactMap { line, lineOrigin in
            var union = CGRect.null
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                guard attributes[keywordKey.rawValue] != nil else { continue }
                var positions = [CGPoint](repeating: .zero, count: CTRunGetGlyphCount(run))
                CTRunGetPositions(run, CFRange(), &positions)
                var ascent: CGFloat = 0, descent: CGFloat = 0
                let width = CTRunGetTypographicBounds(run, CFRange(), &ascent, &descent, nil)
                let x = positions.map(\.x).min() ?? 0
                union = union.union(CGRect(x: origin.x + lineOrigin.x + x, y: origin.y + lineOrigin.y - descent,
                                           width: width, height: ascent + descent))
            }
            return union.isNull ? nil : union
        }
    }

    private static let keywordKey = NSAttributedString.Key("BoreshKeyword")

    /// Captions sit this far above the frame's bottom edge, clear of the title
    /// and buttons that Shorts and Reels draw over the lowest part.
    static let bottomMargin: CGFloat = 340

    /// `offset` moves the caption from its usual place, in frame pixels, y upwards.
    static func image(_ text: String, style: CaptionStyle, family: String, offset: CGSize = .zero) -> CIImage? {
        let width: CGFloat = 940, padding: CGFloat = 40
        let persian = text.isRightToLeft
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = style == .accent ? (persian ? .right : .left) : .center
        paragraph.baseWritingDirection = persian ? .rightToLeft : .leftToRight
        paragraph.lineSpacing = 6

        // Sizes are the board's, scaled from its 320 pt frame to 1080.
        let baseSize: CGFloat, weight: Int
        switch style {
        case .twoTone: (baseSize, weight) = (62, 9)
        case .glass, .accent: (baseSize, weight) = (64, 9)
        case .layered: (baseSize, weight) = (74, 13)
        case .block, .marker: (baseSize, weight) = (68, 11)
        default: (baseSize, weight) = (68, 9)
        }
        let key = keyword(in: text)
        var string = text
        // Two-Tone gives the keyword a row of its own.
        if style == .twoTone, let key, let range = Range(key, in: text) {
            string = [String(text[..<range.lowerBound]), String(text[range]), String(text[range.upperBound...])]
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        var size = baseSize
        var text1 = NSAttributedString()
        var fitted = CGSize.zero
        // Shrink long lines until they take at most about three rows.
        repeat {
            func font(_ size: CGFloat, _ weight: Int) -> NSFont {
                NSFontManager.shared.font(withFamily: family, traits: .boldFontMask, weight: weight, size: size)
                    ?? .boldSystemFont(ofSize: size)
            }
            let rich = NSMutableAttributedString(string: string, attributes: [
                .font: font(size, weight), .foregroundColor: NSColor.white, .paragraphStyle: paragraph,
            ])
            if [.block, .marker, .twoTone].contains(style), let word = key.flatMap({ Range($0, in: text) }),
               let range = string.range(of: text[word]) {
                let found = NSRange(range, in: string)
                rich.addAttribute(keywordKey, value: true, range: found)
                if style == .twoTone { rich.addAttribute(.font, value: font(size * 1.5, 13), range: found) }
            }
            text1 = rich
            fitted = CTFramesetterSuggestFrameSizeWithConstraints(
                CTFramesetterCreateWithAttributedString(text1), CFRange(), nil,
                CGSize(width: width - padding * 2, height: .greatestFiniteMagnitude), nil)
            size -= 4
        } while fitted.height > (size + 4) * (style == .twoTone ? 6.4 : 5.2) && size >= 36

        let textSize = CGSize(width: ceil(fitted.width) + 2, height: ceil(fitted.height) + 4)
        // Extra room around the text for panels, shadows and glows.
        let canvas = CGSize(width: width, height: textSize.height + padding * 2)
        guard let context = CGContext(
            data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let textRect = CGRect(x: (canvas.width - textSize.width) / 2, y: padding,
                              width: textSize.width, height: textSize.height)

        func layout(_ string: NSAttributedString? = nil) -> CTFrame {
            CTFramesetterCreateFrame(
                CTFramesetterCreateWithAttributedString(string ?? text1), CFRange(),
                CGPath(rect: textRect, transform: nil), nil)
        }
        func draw(_ string: NSAttributedString) {
            CTFrameDraw(layout(string), context)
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
        func softShadow() {
            context.setShadow(offset: CGSize(width: 0, height: -7), blur: 28, color: color(0, 0.92))
        }
        let panel = textRect.insetBy(dx: -padding, dy: -24)
        let panelPath = CGPath(roundedRect: panel, cornerWidth: 36, cornerHeight: 36, transform: nil)

        switch style {
        case .off:
            return nil
        case .obsidian:
            // The app's look: a near-black card with a glowing gold border.
            context.saveGState()
            context.setShadow(offset: .zero, blur: 34, color: color(0xF8CE5C, 0.35))
            context.setFillColor(color(0x10121A, 0.92))
            context.addPath(panelPath)
            context.fillPath()
            context.restoreGState()
            context.setStrokeColor(color(0xF8CE5C, 0.85))
            context.setLineWidth(3)
            context.addPath(panelPath)
            context.strokePath()
            draw(text1)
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
        case .block:
            context.setFillColor(color(0x3E90FF))
            for rect in keywordRects(layout(), origin: textRect.origin) {
                context.addPath(CGPath(roundedRect: rect.insetBy(dx: -16, dy: -4),
                                       cornerWidth: 26, cornerHeight: 26, transform: nil))
            }
            context.fillPath()
            softShadow()
            draw(text1)
        case .marker:
            context.setFillColor(color(0xEB6A12, 0.9))
            for rect in keywordRects(layout(), origin: textRect.origin) {
                // A slightly tilted stroke of the pen under the word.
                context.saveGState()
                context.translateBy(x: rect.midX, y: rect.minY + 14)
                context.rotate(by: .pi / 180)
                context.addPath(CGPath(roundedRect: CGRect(x: -rect.width / 2 - 8, y: -17, width: rect.width + 16, height: 34),
                                       cornerWidth: 17, cornerHeight: 17, transform: nil))
                context.fillPath()
                context.restoreGState()
            }
            softShadow()
            draw(text1)
        case .twoTone:
            softShadow()
            draw(text1)
            context.setShadow(offset: .zero, blur: 0, color: nil)
            for rect in keywordRects(layout(), origin: textRect.origin) {
                context.saveGState()
                context.clip(to: rect.insetBy(dx: -12, dy: 0))
                context.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: color(0x3E90FF, 0.45))
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                draw(text1)
                context.setBlendMode(.sourceIn)
                gradient([0xAAC7FF, 0xD6E3FF, 0x3E90FF], from: CGPoint(x: rect.maxX, y: 0),
                         to: CGPoint(x: rect.minX, y: 0))
                context.endTransparencyLayer()
                context.restoreGState()
            }
        case .glass:
            let card = CGRect(x: 4, y: panel.minY, width: canvas.width - 8, height: panel.height)
            let path = CGPath(roundedRect: card, cornerWidth: 28, cornerHeight: 28, transform: nil)
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -24), blur: 70, color: color(0, 0.45))
            context.setFillColor(color(0x39393B, 0.55))
            context.addPath(path)
            context.fillPath()
            context.restoreGState()
            context.setStrokeColor(color(0xE4E2E4, 0.2))
            context.setLineWidth(3)
            context.addPath(path)
            context.strokePath()
            draw(text1)
        case .layered:
            // Back to front: blurred shadow, navy, blue, black, then the white face.
            let sides = stride(from: 20, through: 2, by: -2).map { ($0, $0 > 14 ? 0x002957 : $0 > 7 ? 0x0A84FF : 0x000000, 0) }
            for (drop, hex, blur) in [(34, 0x000000, 60)] + sides {
                let layer = NSMutableAttributedString(attributedString: text1)
                layer.addAttribute(.foregroundColor,
                                   value: NSColor(cgColor: color(UInt32(hex))) ?? .black,
                                   range: NSRange(location: 0, length: layer.length))
                context.saveGState()
                context.translateBy(x: 0, y: CGFloat(-drop))
                if blur > 0 { context.setShadow(offset: .zero, blur: CGFloat(blur), color: color(0, 0.85)) }
                draw(layer)
                context.restoreGState()
            }
            outline(4, NSColor.black.withAlphaComponent(0.65))
            draw(text1)
        case .accent:
            // The bar sits where reading starts.
            let x = persian ? min(textRect.maxX + 30, canvas.width - 22) : max(textRect.minX - 50, 2)
            let bar = CGRect(x: x, y: textRect.minY, width: 20, height: textRect.height)
            context.saveGState()
            context.setShadow(offset: .zero, blur: 40, color: color(0x3E90FF, 0.85))
            context.setFillColor(color(0x3E90FF))
            context.addPath(CGPath(roundedRect: bar, cornerWidth: 10, cornerHeight: 10, transform: nil))
            context.fillPath()
            context.restoreGState()
            // Shadow first: the gradient below would otherwise recolour it.
            context.saveGState()
            softShadow()
            draw(text1)
            context.restoreGState()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(text1)
            context.setBlendMode(.sourceIn)
            gradient([0xE4E2E4, 0xC0C6D6], from: CGPoint(x: textRect.maxX, y: 0), to: CGPoint(x: textRect.minX, y: 0))
            context.endTransparencyLayer()
        }

        guard let cgImage = context.makeImage() else { return nil }
        // A tall line must not leave the frame where a short one was dragged.
        let y = min(max(bottomMargin + offset.height, 0), VerticalExport.size.height - canvas.height)
        return CIImage(cgImage: cgImage).transformed(by: .init(
            translationX: (VerticalExport.size.width - canvas.width) / 2 + offset.width, y: y))
    }
}

extension String {
    /// Has Hebrew or Arabic-script letters, which covers Persian.
    var isRightToLeft: Bool {
        unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) }
    }
}
