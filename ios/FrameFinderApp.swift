// Frame Finder for iPhone.
// The app shows the Frame Finder website, and does the two things a website can't do well:
//  1. Takes the photo with the iPhone's real camera, at full quality, zoomed to the frame you picked.
//  2. Saves the finished photo straight into Photos.
// The website asks for these through a message handler called "framed" (see nativeShot in index.html).
// Because the app loads the live site, every update to the site shows up in the app with no rebuild.

import SwiftUI
import WebKit
import AVFoundation
import Photos

// The site the app opens, and the only site allowed to use the camera and the "framed" messages
let siteURL = URL(string: "https://justintaanner.github.io/Claude-s-Justin-Respiratory/framefinder/")!
let siteHost = "justintaanner.github.io"

@main
struct FrameFinderApp: App {
    var body: some Scene {
        WindowGroup {
            SiteView()
                .ignoresSafeArea()          // the page lays itself out around the notch and home bar
                .background(Color.black)
                .preferredColorScheme(.dark)
        }
    }
}

struct SiteView: UIViewRepresentable {
    func makeCoordinator() -> Bridge { Bridge() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true              // the live camera plays in the page, not full screen
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "framed")
        let web = WKWebView(frame: .zero, configuration: config)
        web.uiDelegate = context.coordinator
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.bounces = false
        web.load(URLRequest(url: siteURL))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}
}

// Answers the page's messages, and lets the page use the camera and motion sensor without asking again
@MainActor
final class Bridge: NSObject, WKScriptMessageHandlerWithReply, WKUIDelegate {
    let camera = Camera()

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard message.frameInfo.securityOrigin.host == siteHost else { return (nil, "Not allowed") }
        guard let body = message.body as? [String: Any], let op = body["op"] as? String else { return (nil, "Bad message") }
        do {
            switch op {
            case "shoot":                                     // take a photo; the reply is the JPEG as base64
                let zoom = (body["zoom"] as? Double) ?? 1
                let jpeg = try await camera.shoot(zoom: zoom)
                return (jpeg.base64EncodedString(), nil)
            case "save":                                      // save a finished JPEG (base64) to Photos
                guard let text = body["data"] as? String, let data = Data(base64Encoded: text) else { return (nil, "No photo to save") }
                try await saveToPhotos(data)
                return ("ok", nil)
            default:
                return (nil, "Unknown request")
            }
        } catch {
            return (nil, error.localizedDescription)
        }
    }

    // The app has already asked for the camera (the Info tab text), so don't ask again for the page
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == siteHost ? .grant : .deny)
    }

    // the level line uses the motion sensor
    func webView(_ webView: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == siteHost ? .grant : .deny)
    }

    private func saveToPhotos(_ data: Data) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw AppError.noPhotosAccess }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
        }
    }
}

enum AppError: LocalizedError {
    case noCamera, noPhoto, noPhotosAccess
    var errorDescription: String? {
        switch self {
        case .noCamera: return "No camera found"
        case .noPhoto: return "The camera didn’t return a photo"
        case .noPhotosAccess: return "Allow Frame Finder to add photos in Settings › Privacy › Photos"
        }
    }
}

// The real camera. It only runs while taking a photo; the rest of the time the page has the camera.
nonisolated final class Camera: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "camera")
    private var device: AVCaptureDevice?
    private var pending: CheckedContinuation<Data, Error>?

    // Set up once: the 0.5× / 1× / 4× camera on the back, as the Camera app uses it
    private func setUp() throws {
        if device != nil { return }
        guard let d = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        else { throw AppError.noCamera }
        session.beginConfiguration()
        session.sessionPreset = .photo
        let input = try AVCaptureDeviceInput(device: d)
        guard session.canAddInput(input), session.canAddOutput(output) else { session.commitConfiguration(); throw AppError.noCamera }
        session.addInput(input)
        session.addOutput(output)
        output.maxPhotoQualityPrioritization = .quality
        // The biggest photo size the page can handle: iPhone web views can't draw pictures much over
        // 16 million pixels, so this picks 12 MP. The camera is zoomed to the frame, so all of it is your shot.
        let sizes = d.activeFormat.supportedMaxPhotoDimensions.filter { Int($0.width) * Int($0.height) <= 16_000_000 }
        if let best = sizes.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
            output.maxPhotoDimensions = best
        }
        session.commitConfiguration()
        device = d
    }

    // zoom is the Camera app's number: 0.5 = ultra wide, 1 = main lens, 4 = telephoto
    func shoot(zoom: Double) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            queue.async {
                do {
                    try self.setUp()
                    guard let d = self.device else { throw AppError.noCamera }
                    try d.lockForConfiguration()
                    // on the multi-lens camera, zoom factor 1 is the ultra wide; the first switch-over
                    // factor (usually 2) is where the 1× main lens takes over
                    let main = d.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat(truncating: $0) } ?? 1
                    let ultraWide = d.deviceType == .builtInWideAngleCamera ? 1 : main
                    let factor = CGFloat(zoom) * ultraWide
                    d.videoZoomFactor = max(d.minAvailableVideoZoomFactor, min(d.maxAvailableVideoZoomFactor, factor))
                    if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
                    if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
                    d.unlockForConfiguration()
                    if !self.session.isRunning { self.session.startRunning() }
                    Thread.sleep(forTimeInterval: 0.9)            // let the lens switch, focus and exposure settle
                    let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                    settings.maxPhotoDimensions = self.output.maxPhotoDimensions
                    settings.photoQualityPrioritization = .quality
                    if let c = self.output.connection(with: .video), c.isVideoRotationAngleSupported(90) {
                        c.videoRotationAngle = 90                      // the app is portrait only
                    }
                    self.pending = cont
                    self.output.capturePhoto(with: settings, delegate: self)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let cont = pending
        pending = nil
        queue.async { self.session.stopRunning() }          // hand the camera back to the page
        if let error { cont?.resume(throwing: error); return }
        guard let data = photo.fileDataRepresentation() else { cont?.resume(throwing: AppError.noPhoto); return }
        cont?.resume(returning: data)                          // JPEG with the camera details (EXIF) inside
    }
}
