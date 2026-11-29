import AVFoundation
import SwiftUI
import UIKit

/// The camera's picture, upright and whole (letterboxed).
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.backgroundColor = .black
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.upright()
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var previewLayer: AVCaptureVideoPreviewLayer {
            // The layer is made from `layerClass`.
            layer as! AVCaptureVideoPreviewLayer
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            upright()
        }

        func upright() {
            if let c = previewLayer.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 {
                c.videoRotationAngle = 90
            }
        }
    }
}

/// Where the picture sits in a view of `size` (letterboxed), to place taps and marks on it.
struct PictureFrame {
    let rect: CGRect

    init(picture: CGSize, in size: CGSize) {
        rect = AVMakeRect(aspectRatio: picture, insideRect: CGRect(origin: .zero, size: size))
    }

    /// A point of the view, in the picture (0…1); nil outside it.
    func normalized(_ p: CGPoint) -> CGPoint? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        let q = CGPoint(x: (p.x - rect.minX) / rect.width, y: (p.y - rect.minY) / rect.height)
        return (0...1).contains(q.x) && (0...1).contains(q.y) ? q : nil
    }

    /// A point of the picture (0…1), in the view.
    func view(_ q: CGPoint) -> CGPoint {
        CGPoint(x: rect.minX + q.x * rect.width, y: rect.minY + q.y * rect.height)
    }
}
