import AVFoundation
import CoreImage
import CruxKit
import Foundation
import Observation
import UIKit
import Vision

/// What the camera saw in one frame: the hips and wrists in the picture (0…1, top left 0,0), and when (the host clock, as
/// `CACurrentMediaTime`).
struct BodyPoints: Equatable {
    var time: Double
    var hips: CGPoint?
    var rightWrist: CGPoint?
    var leftWrist: CGPoint?

    func wrist(rightHanded: Bool) -> CGPoint? { rightHanded ? rightWrist : leftWrist }
}

/// The table's four corners in the camera picture, found or placed once; the map from the picture to the table.
struct TableMarks: Codable, Equatable {
    /// In the order of `Table.corners`: your end left, your end right, far end right, far end left.
    var corners: [Vec2] = []

    var homography: Homography? { corners.count == 4 ? Homography(from: corners, to: Table.corners) : nil }
}

/// The back camera in portrait, 60 frames a second, and the body in each frame (Vision's body pose).
@Observable
final class CameraService {
    enum Access: Equatable {
        case unknown, granted, denied, unavailable
    }

    private(set) var access: Access = .unknown
    private(set) var running = false
    /// The latest frame's body, for the overlay.
    private(set) var latest: BodyPoints?
    /// The picture's size, upright.
    private(set) var pictureSize = CGSize(width: 720, height: 1280)
    /// The lens's angle across the picture's longer side, in degrees.
    private(set) var fieldOfView: Double?

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored var onBody: ((BodyPoints) -> Void)?
    /// Of the people in a frame (the surest first), the one to follow: the player, not someone waiting beside the table.
    /// The surest when unset or when it says none.
    @ObservationIgnored var choose: (([BodyPoints]) -> Int?)?
    /// A small JPEG of the picture and the body in it, five times a second while `sendPictures` is on (a device follows).
    @ObservationIgnored var onPicture: ((Data, BodyPoints) -> Void)?
    @ObservationIgnored var sendPictures = false {
        didSet {
            guard sendPictures != oldValue else { return }
            let on = sendPictures
            frames.async { self.reader.picturesWanted = on }
        }
    }
    @ObservationIgnored private let queue = DispatchQueue(label: "crux.camera.session")
    @ObservationIgnored private let frames = DispatchQueue(label: "crux.camera.frames")
    @ObservationIgnored private let reader = FrameReader()
    @ObservationIgnored private var configured = false
    @ObservationIgnored private var users = 0

    /// Starts the camera for someone (the Camera sheet, a session); it stops when the last one is done.
    func start() {
        users += 1
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            access = .granted
            run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                    self.access = ok ? .granted : .denied
                    if ok, self.users > 0 { self.run() }
                }
            }
        default:
            access = .denied
        }
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async {
                self.running = false
                self.latest = nil
            }
        }
    }

    /// The next frame as a picture, upright (on the main queue); nil when the camera isn't running.
    func snapshot(_ done: @escaping (CGImage?) -> Void) {
        guard running else {
            done(nil)
            return
        }
        frames.async {
            self.reader.snapshot = { image in DispatchQueue.main.async { done(image) } }
        }
    }

    private func run() {
        reader.onFrame = { [weak self] bodies, time in
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                let i = self.choose?(bodies) ?? 0
                let body = bodies.indices.contains(i) ? bodies[i] : BodyPoints(time: time)
                self.latest = body
                self.onBody?(body)
            }
        }
        reader.onPicture = { [weak self] jpeg, body in
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                self.onPicture?(jpeg, body)
            }
        }
        queue.async {
            if !self.configured { self.configure() }
            guard self.configured else {
                DispatchQueue.main.async { self.access = .unavailable }
                return
            }
            if !self.session.isRunning { self.session.startRunning() }
            let running = self.session.isRunning
            DispatchQueue.main.async { self.running = running }
        }
    }

    /// On the session's queue.
    private func configure() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.setSampleBufferDelegate(reader, queue: frames)
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        if let c = output.connection(with: .video) {
            // Upright frames: Vision's points are then in the picture as it's shown.
            if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            if c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = .off }
        }
        CameraService.choose60(device)
        let d = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let size = CGSize(width: CGFloat(min(d.width, d.height)), height: CGFloat(max(d.width, d.height)))
        // The format's horizontal angle: across the sensor's longer side, which is the upright picture's height.
        let fov = Double(device.activeFormat.videoFieldOfView)
        DispatchQueue.main.async {
            self.pictureSize = size
            self.fieldOfView = fov > 1 ? fov : nil
        }
        configured = true
    }

    /// 720p at 60 fps when the camera has it (light work for Vision), else 1080p at 60.
    private static func choose60(_ device: AVCaptureDevice) {
        for (w, h) in [(Int32(1280), Int32(720)), (Int32(1920), Int32(1080))] {
            let format = device.formats.first { f in
                let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                return d.width == w && d.height == h && f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 60 }
            }
            guard let f = format, (try? device.lockForConfiguration()) != nil else { continue }
            device.activeFormat = f
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 60)
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 60)
            device.unlockForConfiguration()
            return
        }
    }
}

/// Reads each frame: Vision finds the people, and their hips and wrists go on; a small JPEG of it too, when wanted.
private final class FrameReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    /// Each person in the frame, the surest first (none: empty), and the frame's time.
    var onFrame: (([BodyPoints], Double) -> Void)?
    var onPicture: ((Data, BodyPoints) -> Void)?
    /// On the frames' queue only.
    var picturesWanted = false
    /// Takes the next frame as a picture, then is cleared. On the frames' queue only.
    var snapshot: ((CGImage?) -> Void)?
    private var lastPicture = -Double.infinity
    private lazy var context = CIContext()
    private let request = VNDetectHumanBodyPoseRequest()

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        if let take = snapshot {
            snapshot = nil
            var image: CGImage?
            if let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) {
                let frame = CIImage(cvPixelBuffer: pixels)
                image = context.createCGImage(frame, from: frame.extent)
            }
            take(image)
        }
        let handler = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: .up, options: [:])
        guard (try? handler.perform([request])) != nil else { return }
        // Everyone in the frame, the surest first: the app picks the player among them (not a partner waiting beside the
        // table, nor a coach watching).
        let bodies = (request.results ?? []).sorted { $0.confidence > $1.confidence }.map { body -> BodyPoints in
            func point(_ joint: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
                guard let p = try? body.recognizedPoint(joint), p.confidence > 0.3 else { return nil }
                return CGPoint(x: p.location.x, y: 1 - p.location.y)
            }
            return BodyPoints(time: time, hips: point(.root), rightWrist: point(.rightWrist), leftWrist: point(.leftWrist))
        }
        onFrame?(bodies, time)
        picture(sampleBuffer, bodies.first ?? BodyPoints(time: time))
    }

    /// About 200 × 360 pixels, five times a second.
    private func picture(_ sampleBuffer: CMSampleBuffer, _ body: BodyPoints) {
        guard picturesWanted, body.time - lastPicture >= 0.2, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastPicture = body.time
        let image = CIImage(cvPixelBuffer: pixels)
        let k = 360 / max(image.extent.height, 1)
        let small = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
        guard let cg = context.createCGImage(small, from: small.extent),
              let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.5) else { return }
        onPicture?(jpeg, body)
    }
}
