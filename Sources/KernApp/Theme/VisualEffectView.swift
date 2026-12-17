import SwiftUI
import AppKit

// MARK: - NSVisualEffectView SwiftUI Wrapper

/// Clean `NSViewRepresentable` wrapper for macOS `NSVisualEffectView` materials
/// (`.underWindowBackground`, `.sidebar`, `.hudWindow`, `.popover`, etc.).
public struct VisualEffectView: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode
    public let state: NSVisualEffectView.State
    public let isEmphasized: Bool

    public init(
        material: NSVisualEffectView.Material = .underWindowBackground,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .followsWindowActiveState,
        isEmphasized: Bool = false
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
        self.isEmphasized = isEmphasized
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        apply(to: view)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        apply(to: nsView)
    }

    private func apply(to view: NSVisualEffectView) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = isEmphasized
    }

    // MARK: - Convenience Presets

    public static var underWindowBackground: VisualEffectView {
        VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
    }

    public static var sidebar: VisualEffectView {
        VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
    }

    public static var hudWindow: VisualEffectView {
        VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, state: .active)
    }

    public static var popover: VisualEffectView {
        VisualEffectView(material: .popover, blendingMode: .behindWindow, state: .active)
    }
}

// MARK: - Window Configuration Helpers

/// Attaches to the hosting `NSWindow` to configure floating level, corner radius,
/// background drag behavior, and transparent titlebar options without altering hierarchy.
public struct KernWindowConfigurator: NSViewRepresentable {
    public let alwaysOnTop: Bool
    public let cornerRadius: CGFloat?
    public let isMovableByBackground: Bool
    public let titlebarAppearsTransparent: Bool

    public init(
        alwaysOnTop: Bool = false,
        cornerRadius: CGFloat? = nil,
        isMovableByBackground: Bool = false,
        titlebarAppearsTransparent: Bool = true
    ) {
        self.alwaysOnTop = alwaysOnTop
        self.cornerRadius = cornerRadius
        self.isMovableByBackground = isMovableByBackground
        self.titlebarAppearsTransparent = titlebarAppearsTransparent
    }

    public func makeNSView(context: Context) -> WindowObserverNSView {
        let view = WindowObserverNSView()
        view.onAttach = { window in
            apply(to: window)
        }
        return view
    }

    public func updateNSView(_ nsView: WindowObserverNSView, context: Context) {
        nsView.onAttach = { window in
            apply(to: window)
        }
        if let window = nsView.window {
            apply(to: window)
        }
    }

    private func apply(to window: NSWindow) {
        let targetLevel: NSWindow.Level = alwaysOnTop ? .floating : .normal
        if window.level != targetLevel {
            window.level = targetLevel
        }
        if window.isMovableByWindowBackground != isMovableByBackground {
            window.isMovableByWindowBackground = isMovableByBackground
        }
        if window.titlebarAppearsTransparent != titlebarAppearsTransparent {
            window.titlebarAppearsTransparent = titlebarAppearsTransparent
        }
        if let cornerRadius, let contentView = window.contentView {
            contentView.wantsLayer = true
            contentView.layer?.cornerRadius = cornerRadius
            contentView.layer?.masksToBounds = true
        }
    }
}

public final class WindowObserverNSView: NSView {
    var onAttach: ((NSWindow) -> Void)?

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            onAttach?(window)
        }
    }
}

/// Transparent titlebar region that lets standard macOS mouse drags move the enclosing window.
public struct WindowDragArea: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> DragHandleNSView {
        DragHandleNSView()
    }

    public func updateNSView(_ nsView: DragHandleNSView, context: Context) {}

    public final class DragHandleNSView: NSView {
        public override var mouseDownCanMoveWindow: Bool { true }
    }
}

public extension View {
    /// Places a macOS `NSVisualEffectView` backdrop behind the view.
    func kernVisualEffect(
        material: NSVisualEffectView.Material = .underWindowBackground,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .followsWindowActiveState
    ) -> some View {
        background(
            VisualEffectView(
                material: material,
                blendingMode: blendingMode,
                state: state
            )
        )
    }

    /// Toggles floating always-on-top behavior for the enclosing `NSWindow`.
    func kernAlwaysOnTop(_ enabled: Bool) -> some View {
        background(KernWindowConfigurator(alwaysOnTop: enabled))
    }

    /// Configures enclosing `NSWindow` corner clipping and optional background dragging.
    func kernWindowStyle(
        alwaysOnTop: Bool = false,
        cornerRadius: CGFloat? = nil,
        movableByBackground: Bool = false,
        transparentTitlebar: Bool = true
    ) -> some View {
        background(
            KernWindowConfigurator(
                alwaysOnTop: alwaysOnTop,
                cornerRadius: cornerRadius,
                isMovableByBackground: movableByBackground,
                titlebarAppearsTransparent: transparentTitlebar
            )
        )
    }
}
