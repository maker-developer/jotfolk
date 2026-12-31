import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision
import JotfolkCore
import JotfolkDesign

/// Pictures made and worked on here, on the device: nothing is sent anywhere nor paid for.
nonisolated enum CraftPictures {
    enum Step: String, CaseIterable, Sendable {
        case blackAndWhite = "black_and_white", sepia, improve, cutOut = "cut_out", square, wide, tall, round, turn, mirror, caption, join
    }

    struct Trouble: Error { let words: String }

    /// The longest side of what comes out.
    private static let longest: CGFloat = 2_000

    // MARK: Working on one

    static func work(_ picture: CGImage, _ steps: [Step], caption: String, with others: [CGImage]) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            var image = picture
            for step in steps {
                switch step {
                case .blackAndWhite: image = try toned(image) { $0.applyingFilter("CIPhotoEffectNoir") }
                case .sepia: image = try toned(image) { $0.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.75]) }
                case .improve: image = try toned(image) { source in source.autoAdjustmentFilters(options: [.redEye: false]).reduce(source) { $1.setValue($0, forKey: kCIInputImageKey); return $1.outputImage ?? $0 } }
                case .cutOut: image = try cutOut(image)
                case .square: image = cropped(image, to: 1)
                case .wide: image = cropped(image, to: 16.0 / 9)
                case .tall: image = cropped(image, to: 3.0 / 4)
                case .round: image = rounded(cropped(image, to: 1))
                case .turn: image = turned(image)
                case .mirror: image = drawn(CGSize(width: image.width, height: image.height), isClear: hasAlpha(image)) { size, cg in
                    cg.translateBy(x: size.width, y: 0)
                    cg.scaleBy(x: -1, y: 1)
                    UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
                }
                case .caption: image = captioned(image, caption)
                case .join: image = joined([image] + others)
                }
            }
            return image
        }.value
    }

    private static func toned(_ image: CGImage, _ change: (CIImage) -> CIImage) throws -> CGImage {
        let source = CIImage(cgImage: image)
        guard let made = CIContext().createCGImage(change(source).cropped(to: source.extent), from: source.extent) else { throw Trouble(words: "That picture couldn't be worked on.") }
        return made
    }

    /// What stands in front, without what's behind it.
    private static func cutOut(_ image: CGImage) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        do { try handler.perform([request]) } catch { throw Trouble(words: "It couldn't be cut out here.") }
        guard let found = request.results?.first, !found.allInstances.isEmpty else { throw Trouble(words: "Nothing in it stands out from what's behind, so there's nothing to cut out.") }
        let buffer = try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true), whole = CIImage(cvPixelBuffer: buffer)
        guard let made = CIContext().createCGImage(whole, from: whole.extent) else { throw Trouble(words: "It couldn't be cut out here.") }
        return made
    }

    /// Cut to a shape, about what one looks at first.
    private static func cropped(_ image: CGImage, to aspect: CGFloat) -> CGImage {
        let width = CGFloat(image.width), height = CGFloat(image.height), size = width / height > aspect ? CGSize(width: height * aspect, height: height) : CGSize(width: width, height: width / aspect)
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let seen = request.results?.first?.salientObjects?.first?.boundingBox ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let x = min(max(seen.midX * width - size.width / 2, 0), width - size.width), y = min(max((1 - seen.midY) * height - size.height / 2, 0), height - size.height)
        return image.cropping(to: CGRect(origin: CGPoint(x: x, y: y), size: size).integral) ?? image
    }

    private static func rounded(_ image: CGImage) -> CGImage {
        drawn(CGSize(width: image.width, height: image.height), isClear: true) { size, cg in
            cg.addEllipse(in: CGRect(origin: .zero, size: size))
            cg.clip()
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// A quarter turn to the right.
    private static func turned(_ image: CGImage) -> CGImage {
        drawn(CGSize(width: image.height, height: image.width), isClear: hasAlpha(image)) { size, cg in
            cg.translateBy(x: size.width, y: 0)
            cg.rotate(by: .pi / 2)
            UIImage(cgImage: image).draw(in: CGRect(x: 0, y: 0, width: size.height, height: size.width))
        }
    }

    /// Its words along the bottom, over a shade that lets them be read on anything.
    private static func captioned(_ image: CGImage, _ words: String) -> CGImage {
        drawn(CGSize(width: image.width, height: image.height), isClear: hasAlpha(image)) { size, cg in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
            let margin = size.width * 0.055, room = CGSize(width: size.width - margin * 2, height: size.height * 0.45)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 2
            var text = NSAttributedString(), box = CGRect.zero, letters = size.width / 13
            // As large as it can be in three lines or so.
            repeat {
                text = NSAttributedString(string: words, attributes: [.font: SlideText.font(.helvetica, letters, bold: true, italic: false), .foregroundColor: UIColor.white, .paragraphStyle: style])
                box = text.boundingRect(with: room, options: [.usesLineFragmentOrigin], context: nil)
                letters *= 0.9
            } while box.height > min(room.height, letters * 4.4) && letters > 14
            let top = size.height - margin - box.height
            let shade = [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.62).cgColor] as CFArray
            if let light = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shade, locations: [0, 1]) {
                let start = max(top - box.height - margin, 0)
                cg.saveGState()
                cg.clip(to: CGRect(x: 0, y: start, width: size.width, height: size.height - start))
                cg.drawLinearGradient(light, start: CGPoint(x: 0, y: start), end: CGPoint(x: 0, y: size.height), options: [])
                cg.restoreGState()
            }
            text.draw(with: CGRect(x: margin, y: top, width: room.width, height: box.height + 4), options: [.usesLineFragmentOrigin], context: nil)
        }
    }

    /// Several in one, in rows as wide as each other.
    private static func joined(_ images: [CGImage]) -> CGImage {
        guard images.count > 1 else { return images[0] }
        let shapes = images.map { CGFloat($0.width) / CGFloat($0.height) }, wide = shapes.reduce(0, +) / CGFloat(shapes.count) > 1.25
        let across = images.count <= 3 ? (wide ? 1 : images.count) : images.count == 4 ? 2 : 3
        let width: CGFloat = 1_800, gap: CGFloat = 14
        let rows = stride(from: 0, to: images.count, by: across).map { Array(images.indices[$0..<min($0 + across, images.count)]) }
        // One left alone at the end isn't made huge for it.
        let tall = rows.map { row in min((width - gap * CGFloat(row.count - 1)) / row.reduce(0) { $0 + shapes[$1] }, width / shapes[row[0]], width * 0.75) }
        let size = CGSize(width: width, height: tall.reduce(0, +) + gap * CGFloat(rows.count - 1))
        return drawn(size, isClear: false) { size, cg in
            UIColor.white.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            var y: CGFloat = 0
            for (row, height) in zip(rows, tall) {
                let across = row.reduce(0) { $0 + shapes[$1] * height } + gap * CGFloat(row.count - 1)
                var x = (size.width - across) / 2
                for index in row {
                    UIImage(cgImage: images[index]).draw(in: CGRect(x: x, y: y, width: shapes[index] * height, height: height))
                    x += shapes[index] * height + gap
                }
                y += height + gap
            }
        }
    }

    // MARK: New ones

    /// A code any phone's camera reads, with the white it needs around it.
    static func code(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let small = filter.outputImage else { return nil }
        let side = small.extent.width + 6, scale = max((1_000 / side).rounded(.down), 1)
        let big = small.transformed(by: CGAffineTransform(translationX: 3 - small.extent.minX, y: 3 - small.extent.minY)).composited(over: CIImage(color: .white)).cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
            .samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return CIContext().createCGImage(big, from: big.extent)
    }

    /// Numbers, drawn exactly, with their title on top.
    static func chart(_ chart: SlideChart, title: String) async -> CGImage {
        await Task.detached(priority: .userInitiated) {
            // Lying bars take a row each. Its letters are to be read in the thread, as wide as a phone.
            let height: CGFloat = chart.kind == .bars ? min(max(300, 190 + CGFloat(chart.labels.count) * 62), 1_500) : 760
            return drawn(CGSize(width: 1_000, height: height), isClear: false, scale: 1.8) { size, cg in
                UIColor(slide: DeckPalette.chart.background).setFill()
                cg.fill(CGRect(origin: .zero, size: size))
                let margin: CGFloat = 44
                var top = margin
                // The corner at the right is for its button.
                let room = CGSize(width: size.width - margin * 2 - 90, height: 100)
                if !title.isEmpty {
                    let words = NSAttributedString(string: title, attributes: [.font: SlideText.font(.helvetica, 38, bold: true, italic: false), .foregroundColor: UIColor(slide: DeckPalette.chart.ink)])
                    let box = words.boundingRect(with: room, options: [.usesLineFragmentOrigin], context: nil)
                    words.draw(with: CGRect(x: margin, y: top, width: room.width, height: min(box.height + 2, room.height)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
                    top += min(box.height, room.height) + 30
                } else { top += 70 }
                SlideChartPainter(chart: chart, style: SlideTextStyle(face: .helvetica, size: 27, paint: .theme(.soft)), palette: .chart)
                    .paint(in: CGRect(x: margin, y: top, width: size.width - margin * 2, height: size.height - top - margin), cg)
            }
        }.value
    }

    // MARK: Drawing and keeping

    private static func hasAlpha(_ image: CGImage) -> Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) }

    private static func drawn(_ size: CGSize, isClear: Bool, scale wanted: CGFloat = 1, _ draw: (CGSize, CGContext) -> Void) -> CGImage {
        let scale = min(wanted, longest / max(size.width, size.height)), format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = !isClear
        format.preferredRange = .standard
        let made = UIGraphicsImageRenderer(size: size, format: format).image { draw(size, $0.cgContext) }
        return made.cgImage ?? UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }.cgImage!
    }

    /// As a file: what can be seen through needs one that keeps it.
    static func file(of image: CGImage) async -> Data? {
        await Task.detached(priority: .userInitiated) { hasAlpha(image) ? UIImage(cgImage: image).pngData() : UIImage(cgImage: image).jpegData(compressionQuality: 0.9) }.value
    }

    /// One that's kept, the right way up.
    static func opened(_ data: Data) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: longest,
            ] as CFDictionary)
        }.value
    }
}
