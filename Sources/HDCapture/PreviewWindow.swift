import AppKit
import AVFoundation

/// A plain native window. AVFoundation presents the capture surfaces directly.
@MainActor
public final class PreviewWindow: NSObject, NSWindowDelegate {
    public var onClose: (() -> Void)?
    public private(set) var isClosed = false

    private let window: NSWindow
    private let preview: AVCaptureVideoPreviewLayer

    /// Attach the preview before starting the capture session.
    public init(session: AVCaptureSession, resolution: Resolution,
                transform: VideoTransform, title: String, outputSize: Resolution? = nil) throws {
        let target = outputSize ?? resolution
        let size = NSSize(width: target.width, height: target.height)
        let screenSize = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 800)
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let available = NSWindow.contentRect(forFrameRect: NSRect(origin: .zero, size: screenSize), styleMask: style)
        let limit = outputSize == nil ? NSSize(width: screenSize.width * 0.85, height: screenSize.height * 0.85)
                                      : available.size
        let scale = min(1, limit.width / size.width, limit.height / size.height)
        let frame = NSRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        window = NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init()

        guard let connection = preview.connection else {
            preview.session = nil
            throw CaptureError("preview_unavailable", "The capture session has no video connection for preview.")
        }
        let rotation = transform.nativeRotation
        let mirrored = transform.nativeMirrored
        guard connection.isVideoRotationAngleSupported(CGFloat(rotation)),
              !mirrored || connection.isVideoMirroringSupported else {
            preview.session = nil
            throw CaptureError("unsupported_transform", "The preview connection does not support the requested rotation or flip.")
        }
        connection.videoRotationAngle = CGFloat(rotation)
        connection.automaticallyAdjustsVideoMirroring = false
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = mirrored
        }

        window.title = title
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentAspectRatio = size
        window.minSize = NSSize(width: 160, height: 120)
        window.delegate = self
        let view = PreviewView(preview: preview, frame: frame, aspect: outputSize == nil ? nil : size)
        window.contentView = view
        window.center()
    }

    public func show() {
        NSApplication.shared.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    public func close() {
        window.close()
    }

    public func windowWillClose(_ notification: Notification) {
        guard !isClosed else { return }
        isClosed = true
        onClose?()
    }
}

@MainActor
private final class PreviewView: NSView {
    private let preview: AVCaptureVideoPreviewLayer
    private let aspect: NSSize?

    init(preview: AVCaptureVideoPreviewLayer, frame: NSRect, aspect: NSSize?) {
        self.preview = preview
        self.aspect = aspect
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        preview.videoGravity = aspect == nil ? .resizeAspect : .resize
        layer?.addSublayer(preview)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Full screen can override the window's aspect constraint. Keep the corrected image centered.
        preview.frame = aspect.map { AVMakeRect(aspectRatio: $0, insideRect: bounds) } ?? bounds
        CATransaction.commit()
    }
}
