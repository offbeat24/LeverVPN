import AppKit
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var item: NSStatusItem!
    private var form: SettingsForm!
    private let bubble = Bubble()
    private var bridge: WidgetBridge?
    private var pendingURLs: [URL] = []
    private let updates = UpdateController()
    private var leaving = false, started = false

    func applicationDidFinishLaunching(_ n: Notification) {
        #if TESTING
        let env = ProcessInfo.processInfo.environment
        model = AppModel(store: .init(service: env["LEVER_TEST_KEYCHAIN"]!), helper: .init(service: env["LEVER_TEST_SERVICE"]!, options: []))
        // 시험 실행은 메뉴바 아이콘과 창을 화면에 띄우지 않는다.
        selfTest(user: env["LEVER_TEST_USER"]!, image: env["LEVER_TEST_IMAGE"]!)
        #else
        model = AppModel()
        form = SettingsForm(profile: model.profile) { [weak self] p, password in
            guard let self else { return }
            try self.bubble.hold { try self.model.save(p, password: password) }
        }
        bubble.busy = { [weak self] in self.map { $0.form.saving || $0.form.question != nil } ?? false }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        bridge = WidgetBridge()
        model.onChange = { [weak self] in self?.refresh() }
        installEditMenu(); refresh()
        // 메뉴바에 아이콘 자리가 잡힌 뒤에 말풍선을 붙인다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self.start() } }
        #endif
    }

    private func start() {
        prepare(); started = true
        let urls = pendingURLs; pendingURLs = []; handle(urls)
    }

    /// 도우미가 이 버전에 맞게 설치돼 있지 않으면 설치를 안내한다.
    private func prepare() {
        if let r = Installer.takeUpdateResult() { tell(r.ok ? "업데이트 완료" : "업데이트하지 못했습니다", r.text) }
        if !Installer.ready { installHelper() } else if model.profile == nil { showSettings() }
        updates.start()
    }

    @objc private func installHelper() {
        guard Installer.inApplications else {
            return tell("응용 프로그램 폴더로 옮겨 주세요", "LeverVPN을 종료하고 응용 프로그램 폴더로 옮긴 뒤 다시 여세요.")
        }
        guard ask("LeverVPN 설치를 마칠까요?", "VPN 연결에 필요한 구성 요소를 설치합니다. Mac 관리자 암호를 한 번 묻습니다.", "설치") else { return }
        switch Installer.setup() {
        case .done: model.reload(); if model.profile == nil { showSettings() }
        case .cancelled: break
        case .failed(let m): tell("설치하지 못했습니다", m)
        }
    }

    @objc private func checkUpdate() {
        updates.check { [weak self] e in
            guard let self else { return }
            if let e { self.tell(e == .notNewer ? "최신 버전입니다" : "업데이트 확인", e == .notNewer ? "지금 LeverVPN \(Installer.version)을(를) 쓰고 있습니다." : e.message) } else { self.update() }
        }
    }

    @objc private func update() {
        guard let v = updates.available?.version else { return }
        let connected = model.status.phase != .disconnected
        guard ask("LeverVPN \(v)(으)로 업데이트할까요?", (connected ? "설치하는 동안 VPN 연결이 끊깁니다. 하던 작업을 먼저 저장하세요. " : "") + "Mac 관리자 암호를 묻고, 끝나면 앱이 다시 열립니다.", connected ? "연결 끊고 업데이트" : "업데이트") else { return }
        updates.download { [weak self] r in
            guard let self else { return }
            switch r {
            case .failure(let e): self.tell("업데이트하지 못했습니다", e.message)
            case .success(let directory):
                let o = Installer.update(directory)
                try? FileManager.default.removeItem(atPath: directory)
                switch o {
                case .done: self.leaving = true; NSApp.terminate(nil)
                case .cancelled: break
                case .failed(let m): self.tell("업데이트하지 못했습니다", m)
                }
            }
        }
    }

    @objc private func uninstall() {
        guard ask("LeverVPN을 삭제할까요?", "앱, 도우미, 저장한 접속 정보를 모두 지웁니다. 되돌릴 수 없습니다." + (model.status.phase == .disconnected ? "" : " VPN 연결도 끊깁니다."), "삭제") else { return }
        switch Installer.uninstall() {
        case .done: model.deleteProfile(); leaving = true; NSApp.terminate(nil)
        case .cancelled: break
        case .failed(let m): tell("삭제하지 못했습니다", m)
        }
    }

    private func ask(_ title: String, _ text: String, _ ok: String) -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        a.addButton(withTitle: ok); a.addButton(withTitle: "취소")
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }
    private func tell(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }

    private func refresh() {
        let icon: MenuBarIcon.Kind = switch model.status.phase {
        case .connected: .lever(.up)
        case .connecting, .disconnecting: .lever(.middle)
        case .disconnected: model.problem == nil ? .lever(.down) : .alert
        }
        let text = "LeverVPN: " + model.title
        item.button?.image = MenuBarIcon.image(icon, description: text)
        let hint = iconClick(1).hint
        item.button?.toolTip = [text, model.problem, hint + ". 오른쪽 클릭하면 메뉴가 나옵니다"].compactMap { $0 }.joined(separator: "\n")
        item.button?.setAccessibilityLabel(text); item.button?.setAccessibilityHelp(hint)
        bridge?.update(model)
    }

    /// 위젯이 보낸 요청. 앱이 꺼져 있었다면 준비가 끝난 뒤 처리한다.
    func application(_ a: NSApplication, open urls: [URL]) {
        if !started { pendingURLs += urls } else { handle(urls) }
    }

    private func handle(_ urls: [URL]) {
        // 한 번에 하나만 처리하고, 값이 맞지 않는 요청은 무시한다.
        guard let url = urls.first, let bridge, let action = WidgetState.action(from: url, token: bridge.token) else { return }
        switch action {
        case .connect: if model.profile == nil { showSettings() } else { model.connect() }
        case .panel: showPanel()
        case .disconnect: if [.connected, .connecting].contains(model.status.phase) { model.disconnect() }
        }
    }

    /// 이미 켜진 앱을 다시 열면 패널을 보여 준다. 아이콘이 가려져 있을 때 쓸 수 있다.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if started, !bubble.isShown { showPanel() }
        return false
    }

    func applicationWillTerminate(_ n: Notification) { bridge?.appWillQuit() }

    private func iconClick(_ clicks: Int) -> IconClick {
        .action(phase: model.status.phase, configured: model.profile != nil, installed: Installer.ready, clicks: clicks)
    }

    /// 왼쪽 클릭은 스위치처럼 켜고 끈다. 오른쪽 클릭은 메뉴를 연다.
    @objc private func clicked() {
        let e = NSApp.currentEvent
        // 말풍선이 열려 있을 때 아이콘을 누르면 닫기만 한다.
        if bubble.isShown { bubble.close(); return }
        let wantsMenu = e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true
        if wantsMenu { return showMenu() }
        switch iconClick(e?.clickCount ?? 1) {
        case .connect:
            model.connect()
            // Keychain처럼 바로 실패하면 원인을 보여 준다.
            if model.status.phase == .disconnected, model.problem != nil { showMenu() }
        case .settings: showSettings(fromIcon: true)
        case .disconnect: model.disconnect()
        case .menu: showMenu()
        case .none: break
        }
    }

    private func showMenu() {
        let menu = NSMenu(); menu.autoenablesItems = false
        func add(_ t: String, _ a: Selector?, key: String = "") {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: key); i.target = self; i.isEnabled = a != nil; menu.addItem(i)
        }
        add(model.title, nil)
        if let t = model.status.connectedAt { add("시작 " + t.formatted(date: .omitted, time: .shortened), nil) }
        if let p = model.problem { add(p, nil) }
        if model.status.serverDNSIgnored { add("서버가 준 DNS는 적용하지 않았습니다", nil) }
        if model.status.routesIncomplete { add("일부 사내 경로를 추가하지 못했습니다", nil) }
        menu.addItem(.separator())
        switch model.status.phase {
        case .disconnected: add(model.problem == nil ? "연결" : "다시 연결", model.profile == nil ? nil : #selector(connect))
        case .connecting: add("연결 취소", #selector(disconnect))
        case .connected: add("연결 해제", #selector(disconnect))
        case .disconnecting: add("연결 해제 중…", nil)
        }
        menu.addItem(.separator())
        if !Installer.ready { add("도우미 설치…", #selector(installHelper)) }
        if updates.busy { add("업데이트 확인 중…", nil) }
        else if let v = updates.available?.version { add("\(v)(으)로 업데이트…", #selector(update)) }
        else if updates.enabled { add("업데이트 확인…", #selector(checkUpdate)) }
        add("설정…", #selector(settingsFromMenu), key: ","); if FileManager.default.fileExists(atPath: HelperInfo.directory + "/uninstall.sh") { add("LeverVPN 삭제…", #selector(uninstall)) }
        add("LeverVPN 종료", #selector(quit), key: "q")
        item.menu = menu; item.button?.performClick(nil); item.menu = nil
    }

    @objc private func connect() { model.connect() }
    @objc private func disconnect() { model.disconnect() }

    /// 메뉴가 완전히 닫힌 다음에 말풍선을 연다.
    @objc private func settingsFromMenu() { DispatchQueue.main.async { MainActor.assumeIsolated { self.showSettings(fromIcon: true) } } }

    private func showSettings(fromIcon: Bool = false) {
        form.reopen(model.profile)
        bubble.show(SettingsView(model: model, form: form), icon: item.button, fromIcon: fromIcon)
    }

    private func showPanel() {
        // 확인 창이나 관리자 암호 창이 뜨는 일은 말풍선을 닫은 뒤에 한다.
        func after(_ a: @escaping () -> Void) -> () -> Void { { [weak self] in self?.bubble.close(); a() } }
        let actions = PanelView.Actions(
            connect: { [weak self] in guard let self else { return }; self.bubble.hold { self.model.connect() } },
            disconnect: { [weak self] in self?.model.disconnect() },
            settings: { [weak self] in self?.showSettings() },
            update: after { [weak self] in guard let self else { return }; if self.updates.available == nil { self.checkUpdate() } else { self.update() } },
            install: after { [weak self] in self?.installHelper() },
            quit: after { NSApp.terminate(nil) })
        bubble.show(PanelView(model: model, updates: updates, needsInstall: !Installer.ready, actions: actions), icon: item.button, fromIcon: false)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard !leaving, model.status.phase != .disconnected else { return .terminateNow }
        let a = NSAlert(); a.messageText = "LeverVPN을 종료할까요?"; a.informativeText = "종료하면 VPN 연결도 끊깁니다."
        a.addButton(withTitle: "연결 끊고 종료"); a.addButton(withTitle: "취소")
        NSApp.activate(ignoringOtherApps: true)
        // 앱이 끝나면 도우미가 연결을 정리한다.
        return a.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    #if TESTING
    /// 가짜 엔진으로 저장, 연결, 화면을 확인하고 끝난다. 시험용 Keychain 항목은 지운다.
    private func selfTest(user: String, image: String) {
        let p = Profile(host: "vpn.example.test", port: 443, username: user, certificate: String(repeating: "ab", count: 32))
        do {
            try model.save(p, password: "a#b 한글")
            print("keychain", try model.store.profile() == p && model.store.password() == "a#b 한글")
        } catch { print("keychain false") }
        let view = NSHostingView(rootView: SettingsView(model: model, form: .init(profile: model.profile) { _, _ in }))
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 530)
        var seen: [String] = []
        model.onChange = { [weak self] in
            guard let self else { return }
            if seen.last != self.model.title { seen.append(self.model.title) }
        }
        model.connect()
        var waited = 0
        // 연결되거나 실패할 때까지 기다린 뒤, 이후 변화도 볼 수 있게 잠시 더 둔다.
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { t in
            waited += 1
            let settled = MainActor.assumeIsolated { seen.contains("연결됨") || self.model.problem != nil }
            guard settled || waited > 150 else { return }
            t.invalidate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            view.layoutSubtreeIfNeeded()
            if let r = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: image))
            }
            self.model.disconnect()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                print("states", seen.joined(separator: " > ")); print("problem", self.model.problem ?? "-")
                self.model.deleteProfile(); print("deleted", (try? self.model.store.password()) == .some(nil))
                fflush(stdout); exit(0)
            }
            }
        }
    }
    #endif

    /// 메뉴바 전용 앱도 입력창에서 붙여넣기 단축키를 쓸 수 있게 한다.
    private func installEditMenu() {
        let main = NSMenu(), edit = NSMenuItem(), sub = NSMenu(title: "편집")
        for (t, a, k) in [("오려두기", #selector(NSText.cut(_:)), "x"), ("복사", #selector(NSText.copy(_:)), "c"),
                          ("붙여넣기", #selector(NSText.paste(_:)), "v"), ("전체 선택", #selector(NSText.selectAll(_:)), "a"),
                          ("닫기", #selector(NSWindow.performClose(_:)), "w")] { sub.addItem(withTitle: t, action: a, keyEquivalent: k) }
        edit.submenu = sub; main.addItem(edit); NSApp.mainMenu = main
    }
}

LaunchEnvironment.repair()
let delegate = MainActor.assumeIsolated { AppDelegate() }
MainActor.assumeIsolated {
    NSApplication.shared.delegate = delegate
    #if TESTING
    NSApplication.shared.setActivationPolicy(.prohibited)
    #else
    NSApplication.shared.setActivationPolicy(.accessory)
    #endif
}
NSApplication.shared.run()
