import CoreImage
import CruxKit
import UIKit
import Vision

/// The quadrilaterals in a picture that may be the table (Vision's rectangles, as the Notes app finds a page), and a
/// table drawn as the tripod sees it, for the UI tests, which have no camera.
enum TableDetector {
    /// Quadrilaterals in `image` (0…1, top left 0,0), from the picture as it is and in grey with more contrast.
    static func quads(in image: CGImage) -> [[Vec2]] {
        var found: [[Vec2]] = []
        for source in [image, contrasted(image)].compactMap({ $0 }) {
            let request = VNDetectRectanglesRequest()
            // A table seen from behind its far end: a long trapezoid, its corners far from square.
            request.minimumAspectRatio = 0.1
            request.maximumAspectRatio = 1
            request.quadratureTolerance = 45
            request.minimumSize = 0.15
            request.minimumConfidence = 0.2
            request.maximumObservations = 12
            let handler = VNImageRequestHandler(cgImage: source, orientation: .up)
            guard (try? handler.perform([request])) != nil else { continue }
            for r in request.results ?? [] {
                found.append([r.topLeft, r.topRight, r.bottomRight, r.bottomLeft].map { Vec2(Double($0.x), 1 - Double($0.y)) })
            }
        }
        return found
    }

    private static func contrasted(_ image: CGImage) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIColorControls") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(0, forKey: kCIInputSaturationKey)
        filter.setValue(1.6, forKey: kCIInputContrastKey)
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: input.extent)
    }

    /// A table where the tripod usually sees it (`TableFinder.guess`), on a floor, with its white lines and net.
    static func sample(size: CGSize = CGSize(width: 720, height: 1280)) -> CGImage? {
        guard let toPicture = Homography(from: Table.corners, to: TableFinder.guess) else { return nil }
        func at(_ x: Double, _ y: Double) -> CGPoint {
            let p = toPicture.apply(Vec2(x, y)) ?? .zero
            return CGPoint(x: p.x * size.width, y: p.y * size.height)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            // The wall, then the floor.
            UIColor(white: 0.86, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.62, green: 0.47, blue: 0.38, alpha: 1).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.28, width: size.width, height: size.height * 0.72))
            // The table top, its white edges and centre line.
            let top = UIBezierPath()
            top.move(to: at(0, Table.length))
            top.addLine(to: at(Table.width, Table.length))
            top.addLine(to: at(Table.width, 0))
            top.addLine(to: at(0, 0))
            top.close()
            UIColor(red: 0.06, green: 0.16, blue: 0.34, alpha: 1).setFill()
            top.fill()
            UIColor.white.setStroke()
            top.lineWidth = 5
            top.stroke()
            let centre = UIBezierPath()
            centre.move(to: at(Table.width / 2, 0))
            centre.addLine(to: at(Table.width / 2, Table.length))
            centre.lineWidth = 2
            centre.stroke()
            // The net, across the middle.
            let net = UIBezierPath()
            net.move(to: at(-15, Table.length / 2))
            net.addLine(to: at(Table.width + 15, Table.length / 2))
            UIColor(white: 0.2, alpha: 0.85).setStroke()
            net.lineWidth = 8
            net.stroke()
        }
        return image.cgImage
    }
}
