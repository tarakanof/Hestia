import AVFoundation
import HestiaKit
import UIKit
import Vision

/// iPadOS's camera permission.
struct SystemCameraPermission: CameraPermission {
    func status() -> CameraAccess {
        guard FrontCamera.device() != nil else { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined: return .notDetermined
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .unavailable
        @unknown default: return .unavailable
        }
    }

    func request() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }
}

/// The front camera, one frame at a time: each `takeFrame()` starts the capture
/// session, waits for exposure to settle, keeps one frame and stops the session,
/// so the camera (and its green light) is on only for about a second.
///
/// The session is configured once and kept stopped between frames; after a
/// minute without a request it is released, so Night or presence turned off
/// costs no memory. All session state lives on `queue`.
final class FrontCamera: NSObject, PresenceCamera, @unchecked Sendable {
    /// Frames before this are never used: the session has just started.
    static let shortestSettle: TimeInterval = 0.5
    /// Use the frame even if exposure is still adjusting by then.
    static let longestSettle: TimeInterval = 2
    /// Give up on a frame that never comes (camera busy or interrupted).
    static let frameTimeout: TimeInterval = 4
    /// Release the session when no frame was asked for this long.
    static let releaseAfter: TimeInterval = 60

    struct NoFrame: Error {}

    static func device() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    }

    private let queue = DispatchQueue(label: "hestia.presence.camera")
    private var session: AVCaptureSession?
    private var device: AVCaptureDevice?
    private var output: AVCaptureVideoDataOutput?
    private var waiting: CheckedContinuation<CapturedBuffer, Error>?
    private var startedAt = Date.distantPast
    private var lastRequest = Date.distantPast
    private var request = 0

    func takeFrame() async throws -> any PresenceFrame {
        let orientation = await Self.interfaceOrientation()
        let buffer = try await withCheckedThrowingContinuation { continuation in
            queue.async { self.begin(continuation, orientation: orientation) }
        }.buffer
        return VisionFrame(buffer: buffer, brightness: Self.meanBrightness(of: buffer))
    }

    // MARK: On `queue`

    private func begin(_ continuation: CheckedContinuation<CapturedBuffer, Error>, orientation: AVCaptureVideoOrientation) {
        guard waiting == nil, let session = configuredSession() else {
            continuation.resume(throwing: NoFrame())
            return
        }
        if let connection = output?.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = orientation
        }
        request += 1
        let current = request
        waiting = continuation
        startedAt = Date()
        lastRequest = startedAt
        session.startRunning()
        queue.asyncAfter(deadline: .now() + Self.frameTimeout) { [weak self] in
            guard let self, self.request == current else { return }
            self.finish(.failure(NoFrame()))
        }
        queue.asyncAfter(deadline: .now() + Self.releaseAfter + 1) { [weak self] in
            self?.releaseIfUnused()
        }
    }

    private func configuredSession() -> AVCaptureSession? {
        if let session { return session }
        guard let device = Self.device(), let input = try? AVCaptureDeviceInput(device: device) else {
            return nil
        }
        let session = AVCaptureSession()
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        // Small frames are enough to find a person and keep memory low.
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            return nil
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        self.session = session
        self.device = device
        self.output = output
        Log.presence.notice("camera session configured")
        return session
    }

    private func finish(_ result: Result<CapturedBuffer, Error>) {
        session?.stopRunning()
        request += 1
        let continuation = waiting
        waiting = nil
        continuation?.resume(with: result)
    }

    private func releaseIfUnused() {
        guard waiting == nil, session != nil,
              Date().timeIntervalSince(lastRequest) >= Self.releaseAfter
        else { return }
        output?.setSampleBufferDelegate(nil, queue: nil)
        session = nil
        output = nil
        device = nil
        Log.presence.notice("camera session released")
    }

    // MARK: Helpers

    @MainActor
    private static func interfaceOrientation() -> AVCaptureVideoOrientation {
        let scene = UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene
        // Hestia is landscape only; the camera's frames are turned to match, so
        // Vision sees people upright.
        return scene?.interfaceOrientation == .landscapeLeft ? .landscapeLeft : .landscapeRight
    }

    /// Mean of the luma plane, sampled on a grid: 0 black ... 1 white.
    static func meanBrightness(of buffer: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPlaneCount(buffer) > 0,
              let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)
        else { return 0 }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        let step = 8
        var total = 0, count = 0
        for y in stride(from: 0, to: height, by: step) {
            let row = pixels + y * rowBytes
            for x in stride(from: 0, to: width, by: step) {
                total += Int(row[x])
                count += 1
            }
        }
        return count == 0 ? 0 : Double(total) / Double(count) / 255
    }
}

extension FrontCamera: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Called on `queue`.
        guard waiting != nil, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let elapsed = Date().timeIntervalSince(startedAt)
        guard elapsed >= Self.shortestSettle else { return }
        if device?.isAdjustingExposure == true, elapsed < Self.longestSettle { return }
        finish(.success(CapturedBuffer(buffer: buffer)))
    }
}

/// A frame handed from the camera queue to the one detection that reads it;
/// nothing else holds it.
struct CapturedBuffer: @unchecked Sendable {
    let buffer: CVPixelBuffer
}

/// One frame from the front camera, looked at once and dropped.
struct VisionFrame: PresenceFrame, @unchecked Sendable {
    /// Body boxes below this confidence don't count.
    static let bodyConfidence: Float = 0.5

    let buffer: CVPixelBuffer
    let brightness: Double

    /// Upper bodies first (a person standing at the panel); faces when no body
    /// is found (someone close up, or partly out of frame).
    func containsPerson() async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try detect() })
            }
        }
    }

    private func detect() throws -> Bool {
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up)
        let bodies = VNDetectHumanRectanglesRequest()
        try handler.perform([bodies])
        if bodies.results?.contains(where: { $0.confidence >= Self.bodyConfidence }) == true {
            return true
        }
        let faces = VNDetectFaceRectanglesRequest()
        try handler.perform([faces])
        return faces.results?.isEmpty == false
    }
}
