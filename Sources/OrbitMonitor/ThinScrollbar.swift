import AppKit
import SwiftUI

private struct ScrollMetrics: Equatable, Sendable {
    var viewportSize: CGSize = .zero
    var contentSize: CGSize = .zero
    var progressX: CGFloat = 0
    var progressY: CGFloat = 0
}

private struct NativeScrollerHider: NSViewRepresentable {
    let trigger: Bool
    let onMetrics: @MainActor (ScrollMetrics) -> Void

    final class AnchorView: NSView {
        var onMount: ((NSView) -> Void)?

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            onMount?(self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onMount?(self)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onMetrics: onMetrics)
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView(frame: .zero)
        let coordinator = context.coordinator
        view.onMount = { anchor in
            coordinator.attach(from: anchor)
        }
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        _ = trigger
        context.coordinator.onMetrics = onMetrics
        context.coordinator.attach(from: nsView)
    }

    @MainActor
    final class Coordinator: NSObject {
        var onMetrics: @MainActor (ScrollMetrics) -> Void
        private weak var scrollView: NSScrollView?
        private weak var observedClipView: NSClipView?
        private weak var observedDocumentView: NSView?
        private var observations: [NSKeyValueObservation] = []
        private var observingStyleNotification = false
        private var lastReported = ScrollMetrics()

        init(onMetrics: @escaping @MainActor (ScrollMetrics) -> Void) {
            self.onMetrics = onMetrics
        }

        func attach(from view: NSView) {
            guard let target = Self.findScrollView(from: view) else { return }
            let isNewScrollView = scrollView !== target

            if isNewScrollView {
                scrollView = target
                observations.forEach { $0.invalidate() }
                observations = [
                    target.observe(\.scrollerStyle, options: [.new]) { [weak self] _, change in
                        if change.newValue != .overlay {
                            Task { @MainActor [weak self] in
                                self?.enforceHiddenNow()
                            }
                        }
                    },
                    target.observe(\.hasVerticalScroller, options: [.new]) { [weak self] _, change in
                        if change.newValue == true {
                            Task { @MainActor [weak self] in
                                self?.enforceHiddenNow()
                            }
                        }
                    },
                    target.observe(\.hasHorizontalScroller, options: [.new]) { [weak self] _, change in
                        if change.newValue == true {
                            Task { @MainActor [weak self] in
                                self?.enforceHiddenNow()
                            }
                        }
                    }
                ]

                if !observingStyleNotification {
                    observingStyleNotification = true
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(preferredStyleDidChange),
                        name: NSScroller.preferredScrollerStyleDidChangeNotification,
                        object: nil
                    )
                }
            }

            observeScrollGeometry(for: target)
            enforceHiddenNow()
            reportMetricsDeferred()
        }

        private func observeScrollGeometry(for scrollView: NSScrollView) {
            let clipView = scrollView.contentView
            if observedClipView !== clipView {
                if let previous = observedClipView {
                    NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: previous)
                    NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: previous)
                }
                observedClipView = clipView
                clipView.postsBoundsChangedNotifications = true
                clipView.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(scrollGeometryDidChange),
                    name: NSView.boundsDidChangeNotification,
                    object: clipView
                )
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(scrollGeometryDidChange),
                    name: NSView.frameDidChangeNotification,
                    object: clipView
                )
            }

            let docView = scrollView.documentView
            if observedDocumentView !== docView {
                if let previous = observedDocumentView {
                    NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: previous)
                }
                observedDocumentView = docView
                if let docView {
                    docView.postsFrameChangedNotifications = true
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(scrollGeometryDidChange),
                        name: NSView.frameDidChangeNotification,
                        object: docView
                    )
                }
            }
        }

        @objc private func preferredStyleDidChange(_ notification: Notification) {
            enforceHiddenNow()
        }

        @objc private func scrollGeometryDidChange(_ notification: Notification) {
            reportMetricsDeferred()
        }

        func enforceHiddenNow() {
            guard let scrollView else { return }
            if scrollView.scrollerStyle != .overlay {
                scrollView.scrollerStyle = .overlay
            }
            if scrollView.hasVerticalScroller {
                scrollView.hasVerticalScroller = false
            }
            if scrollView.hasHorizontalScroller {
                scrollView.hasHorizontalScroller = false
            }
            if scrollView.verticalScroller?.isHidden == false {
                scrollView.verticalScroller?.isHidden = true
            }
            if scrollView.horizontalScroller?.isHidden == false {
                scrollView.horizontalScroller?.isHidden = true
            }
        }

        private func reportMetricsDeferred() {
            Task { @MainActor [weak self] in
                self?.reportMetricsNow()
            }
        }

        private func reportMetricsNow() {
            guard let scrollView else { return }
            observeScrollGeometry(for: scrollView)

            let viewport = scrollView.contentView.bounds.size
            let docView = scrollView.documentView
            let content = docView?.frame.size ?? .zero
            let visible = scrollView.documentVisibleRect
            let docOrigin = docView?.bounds.origin ?? .zero
            let isFlipped = docView?.isFlipped ?? true

            let maxY = max(0, content.height - viewport.height)
            let progressY: CGFloat
            if maxY > 1 {
                let rawY = visible.minY - docOrigin.y
                let normalized = min(1, max(0, rawY / maxY))
                progressY = isFlipped ? normalized : (1 - normalized)
            } else {
                progressY = 0
            }

            let maxX = max(0, content.width - viewport.width)
            let progressX: CGFloat
            if maxX > 1 {
                let rawX = visible.minX - docOrigin.x
                progressX = min(1, max(0, rawX / maxX))
            } else {
                progressX = 0
            }

            let next = ScrollMetrics(
                viewportSize: viewport,
                contentSize: content,
                progressX: progressX,
                progressY: progressY
            )
            guard Self.differsSignificantly(next, from: lastReported) else { return }
            lastReported = next
            onMetrics(next)
        }

        private static func differsSignificantly(_ a: ScrollMetrics, from b: ScrollMetrics) -> Bool {
            abs(a.viewportSize.width - b.viewportSize.width) > 0.5
                || abs(a.viewportSize.height - b.viewportSize.height) > 0.5
                || abs(a.contentSize.width - b.contentSize.width) > 0.5
                || abs(a.contentSize.height - b.contentSize.height) > 0.5
                || abs(a.progressX - b.progressX) > 0.002
                || abs(a.progressY - b.progressY) > 0.002
        }

        private static func findScrollView(from view: NSView) -> NSScrollView? {
            if let enclosing = view.enclosingScrollView {
                return enclosing
            }
            var current = view.superview
            while let candidate = current {
                if let scrollView = candidate as? NSScrollView {
                    return scrollView
                }
                current = candidate.superview
            }
            return nil
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }
}

/// 全局统一滚动容器：纯 SwiftUI 渲染 4pt 超细半透明胶囊滑块，由底层 NSScrollView 精确驱动，仅悬停时淡入显示。
struct ThinScrollView<Content: View>: View {
    private let axes: Axis.Set
    private let content: Content

    @Environment(\.appTheme) private var theme
    @State private var isHovering = false
    @State private var metrics = ScrollMetrics()

    private let trackInset: CGFloat = 2
    private let thumbThickness: CGFloat = 4
    private let minThumbLength: CGFloat = 20

    init(_ axes: Axis.Set = .vertical, @ViewBuilder content: () -> Content) {
        self.axes = axes
        self.content = content()
    }

    private var thumbColor: Color {
        theme.isDark ? Color.white.opacity(0.32) : theme.palette.ink.opacity(0.28)
    }

    private var canScrollVertical: Bool {
        axes.contains(.vertical)
            && metrics.viewportSize.height > 8
            && metrics.contentSize.height > metrics.viewportSize.height + 1
    }

    private var canScrollHorizontal: Bool {
        axes.contains(.horizontal)
            && metrics.viewportSize.width > 8
            && metrics.contentSize.width > metrics.viewportSize.width + 1
    }

    private var verticalThumbHeight: CGFloat {
        let trackHeight = max(0, metrics.viewportSize.height - trackInset * 2)
        guard metrics.contentSize.height > 0 else { return 0 }
        let proportional = trackHeight * (metrics.viewportSize.height / metrics.contentSize.height)
        return min(trackHeight, max(minThumbLength, proportional))
    }

    private var verticalThumbOffsetY: CGFloat {
        let trackHeight = max(0, metrics.viewportSize.height - trackInset * 2)
        return trackInset + (trackHeight - verticalThumbHeight) * metrics.progressY
    }

    private var horizontalThumbWidth: CGFloat {
        let trackWidth = max(0, metrics.viewportSize.width - trackInset * 2)
        guard metrics.contentSize.width > 0 else { return 0 }
        let proportional = trackWidth * (metrics.viewportSize.width / metrics.contentSize.width)
        return min(trackWidth, max(minThumbLength, proportional))
    }

    private var horizontalThumbOffsetX: CGFloat {
        let trackWidth = max(0, metrics.viewportSize.width - trackInset * 2)
        return trackInset + (trackWidth - horizontalThumbWidth) * metrics.progressX
    }

    var body: some View {
        ScrollView(axes, showsIndicators: false) {
            content
                .background(
                    NativeScrollerHider(trigger: isHovering) { updated in
                        metrics = updated
                    }
                    .frame(width: 0, height: 0)
                )
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .topTrailing) {
            if canScrollVertical {
                Capsule()
                    .fill(thumbColor)
                    .frame(width: thumbThickness, height: verticalThumbHeight)
                    .padding(.trailing, trackInset)
                    .offset(y: verticalThumbOffsetY)
                    .allowsHitTesting(false)
                    .opacity(isHovering ? 1 : 0)
                    .animation(.easeInOut(duration: 0.18), value: isHovering)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if canScrollHorizontal {
                Capsule()
                    .fill(thumbColor)
                    .frame(width: horizontalThumbWidth, height: thumbThickness)
                    .padding(.bottom, trackInset)
                    .offset(x: horizontalThumbOffsetX)
                    .allowsHitTesting(false)
                    .opacity(isHovering ? 1 : 0)
                    .animation(.easeInOut(duration: 0.18), value: isHovering)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            isHovering = inside
        }
    }
}
