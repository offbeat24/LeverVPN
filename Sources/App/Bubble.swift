import AppKit
import SwiftUI

/// 메뉴바 아이콘에서 나오는 말풍선. 아이콘이 가려져 있으면 화면 위쪽 가운데에 띄운다.
@MainActor final class Bubble: NSObject, NSPopoverDelegate {
    private var popover = NSPopover()
    private var anchor: NSPanel?
    private var monitor: Any?
    /// 이 시각까지 일어난 클릭은 Keychain 창에 답한 것이므로 말풍선을 닫지 않는다.
    private var heldUntil: TimeInterval = 0
    /// 서버를 확인하거나 신뢰할지 묻는 동안에는 바깥을 눌러도 닫지 않는다.
    var busy: () -> Bool = { false }
    var isShown: Bool { popover.isShown }

    /// fromIcon은 방금 아이콘을 눌러서 연 경우다. 그때는 아이콘이 보이는 것이 확실하다.
    func show<V: View>(_ view: V, icon: NSStatusBarButton?, fromIcon: Bool) {
        popover.close(); stopMonitor()
        // 닫힘 알림은 늦게 올 수 있으므로 매번 새로 만들어 이전 것과 구분한다.
        popover = NSPopover(); popover.delegate = self
        // 자동으로 닫히게 두면 Keychain 창이 뜰 때도 닫히므로, 바깥 클릭을 직접 보고 닫는다.
        popover.behavior = .applicationDefined
        let host = NSHostingController(rootView: view.onExitCommand { [weak self] in self?.close() })
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        NSApp.activate(ignoringOtherApps: true)
        if let icon, fromIcon || Self.isUsable(icon) {
            popover.show(relativeTo: icon.bounds, of: icon, preferredEdge: .minY)
        } else if let v = placeAnchor().contentView {
            popover.show(relativeTo: v.bounds, of: v, preferredEdge: .minY)
        }
        host.view.window?.makeKey()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak icon] e in
            let time = e.timestamp, point = NSEvent.mouseLocation
            MainActor.assumeIsolated {
                guard let self else { return }
                let onIcon = icon?.window?.frame.contains(point) ?? false
                if Self.shouldClose(clickAt: time, heldUntil: self.heldUntil, busy: self.busy(), onIcon: onIcon) { self.close() }
            }
        }
    }

    func close() { popover.close() }

    /// Keychain 창이 뜰 수 있는 일을 하는 동안 말풍선을 그대로 둔다.
    func hold<T>(_ body: () throws -> T) rethrows -> T {
        defer { heldUntil = ProcessInfo.processInfo.systemUptime }
        return try body()
    }

    func popoverDidClose(_ n: Notification) {
        guard n.object as? NSPopover === popover else { return }
        stopMonitor(); anchor?.orderOut(nil)
    }
    private func stopMonitor() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }

    nonisolated static func shouldClose(clickAt t: TimeInterval, heldUntil: TimeInterval, busy: Bool, onIcon: Bool) -> Bool {
        t > heldUntil && !busy && !onIcon
    }

    /// 아이콘이 화면 안에 있고 노치와 겹치지 않는지
    nonisolated static func isUsable(icon: CGRect, onScreen: Bool, screen: CGRect, notch: ClosedRange<CGFloat>?) -> Bool {
        guard onScreen, icon.width > 0, screen.contains(CGPoint(x: icon.midX, y: icon.midY)), icon.minX >= screen.minX, icon.maxX <= screen.maxX else { return false }
        return notch.map { icon.maxX <= $0.lowerBound || icon.minX >= $0.upperBound } ?? true
    }

    /// 화면 위쪽 가운데, 메뉴바와 노치 바로 아래
    nonisolated static func fallbackPoint(screen: CGRect, visible: CGRect, notchHeight: CGFloat) -> CGPoint {
        CGPoint(x: screen.midX, y: min(visible.maxY, screen.maxY - notchHeight))
    }

    private static func isUsable(_ b: NSStatusBarButton) -> Bool {
        guard let w = b.window, let s = w.screen else { return false }
        var notch: ClosedRange<CGFloat>?
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, l.maxX < r.minX { notch = l.maxX...r.minX }
        return isUsable(icon: w.frame, onScreen: w.isVisible && w.occlusionState.contains(.visible), screen: s.frame, notch: notch)
    }

    /// 말풍선은 붙을 자리가 필요하다. 보이지 않고 눌리지도 않는 작은 창을 그 자리에 둔다.
    private func placeAnchor() -> NSPanel {
        let mouse = NSEvent.mouseLocation
        let p = anchor ?? NSPanel(contentRect: .init(x: 0, y: 0, width: 2, height: 2), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true
        p.level = .statusBar; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; p.hidesOnDeactivate = false
        if let s = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main {
            let q = Self.fallbackPoint(screen: s.frame, visible: s.visibleFrame, notchHeight: s.safeAreaInsets.top)
            p.setFrameOrigin(NSPoint(x: q.x - 1, y: q.y - 2))
        }
        p.orderFrontRegardless(); anchor = p
        return p
    }
}

/// 아이콘이 가려져 있어도 쓸 수 있는 작은 패널
struct PanelView: View {
    struct Actions { var connect, disconnect, settings, update, install, quit: () -> Void }
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateController
    var needsInstall = false
    let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("LeverVPN").font(.caption).foregroundStyle(.secondary)
                Text(model.title).font(.title3.bold())
                if let t = model.status.connectedAt { Text(t.formatted(date: .omitted, time: .shortened) + "부터").font(.callout).foregroundStyle(.secondary) }
                if let p = model.problem { Text(p).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            }
            if needsInstall { main("도우미 설치…", actions.install) } else {
                switch model.status.phase {
                case .disconnected:
                    if model.profile == nil { main("접속 정보 입력", actions.settings) } else { main(model.problem == nil ? "연결" : "다시 연결", actions.connect) }
                case .connecting: main("연결 취소", actions.disconnect)
                case .connected: main("연결 해제", actions.disconnect)
                case .disconnecting: main("연결 해제 중…", {}).disabled(true)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                row("설정…", "gearshape", actions.settings)
                if updates.enabled {
                    row(updates.busy ? "업데이트 확인 중…" : updates.available.map { "\($0.version)(으)로 업데이트…" } ?? "업데이트 확인…", "arrow.down.circle", actions.update).disabled(updates.busy)
                }
                row("LeverVPN 종료", "power", actions.quit)
            }
        }
        .padding(16).frame(width: 260, alignment: .leading)
    }

    private func main(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).frame(maxWidth: .infinity) }.controlSize(.large).buttonStyle(.borderedProminent)
    }
    private func row(_ t: String, _ icon: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Label(t, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}
