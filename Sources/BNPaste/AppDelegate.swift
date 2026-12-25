import AppKit
import BNPasteCore
import Foundation
import ImageIO
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject,
    NSApplicationDelegate,
    NSMenuDelegate,
    CaptureSessionControllerDelegate,
    PinWindowControllerDelegate,
    PreferencesWindowDelegate
{
    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu(title: "BNPaste")
    private let hotKeyManager = GlobalHotKeyManager()
    private let captureService = ScreenCaptureService()
    private let captureSessionController = CaptureSessionController()
    private let launchAtLoginManager = LaunchAtLoginManager()
    private var preferences = AppPreferences.load()
    private var preferencesWindowController: PreferencesWindowController?
    private var aboutWindowController: AboutWindowController?

    private var pinControllers: [PinWindowController] = []
    private var pinsHidden = false
    private let historyStore = CaptureHistoryStore(maxItemCount: 8, maxTotalBytes: 15 * 1024 * 1024)
    private var isCaptureInFlight = false
    private var menuKeyMonitor: Any?
    private var pendingMenuHotKeyAction: HotKeyAction?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        captureSessionController.delegate = self
        setupStatusBarItem()
        setupHotKeys()
        rebuildMenu()

        if !captureService.hasScreenCapturePermission() {
            HUDToastManager.shared.show(message: "BNPaste 已启动 · 请先在菜单栏完成屏幕录制授权", duration: 3.0)
        } else if let conflict = hotKeyManager.conflictSummary {
            HUDToastManager.shared.show(message: "BNPaste 已启动（\(conflict)）", duration: 3.0)
        } else {
            HUDToastManager.shared.show(
                message: "BNPaste 已就绪 · \(preferences.captureHotkey.displayString) 截图 · \(preferences.pasteHotkey.displayString) 贴图",
                duration: 2.0
            )
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregisterAll()
        historyStore.clearAll()
    }

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusMenu.delegate = self
        statusItem.menu = statusMenu
        if let button = statusItem.button {
            if let symbolImage = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "BNPaste")
                ?? NSImage(systemSymbolName: "scissors", accessibilityDescription: "BNPaste")
            {
                symbolImage.isTemplate = true
                button.image = symbolImage
            } else {
                button.title = "BN"
            }
            button.toolTip = "BNPaste 截图贴图工具"
        }
    }

    private func setupHotKeys() {
        hotKeyManager.setHandler(for: .capture) { [weak self] in
            self?.startScreenshotCapture()
        }
        hotKeyManager.setHandler(for: .paste) { [weak self] in
            self?.handlePasteAction()
        }
        hotKeyManager.setHandler(for: .togglePins) { [weak self] in
            self?.toggleAllPinsVisibility()
        }
        _ = hotKeyManager.registerAll(preferences: preferences)
    }

    private func rebuildMenu() {
        let menu = statusMenu
        menu.removeAllItems()

        if let conflict = hotKeyManager.conflictSummary {
            let warningItem = NSMenuItem(title: "⚠ \(conflict)", action: #selector(menuOpenPreferences), keyEquivalent: "")
            warningItem.target = self
            menu.addItem(warningItem)
            menu.addItem(.separator())
        }

        let captureItem = NSMenuItem(
            title: "截图",
            action: #selector(menuStartCapture),
            keyEquivalent: preferences.captureHotkey.appKitKeyEquivalent
        )
        captureItem.keyEquivalentModifierMask = preferences.captureHotkey.appKitModifierMask
        captureItem.target = self
        menu.addItem(captureItem)

        let pasteItem = NSMenuItem(
            title: "贴图",
            action: #selector(menuPasteFromClipboard),
            keyEquivalent: preferences.pasteHotkey.appKitKeyEquivalent
        )
        pasteItem.keyEquivalentModifierMask = preferences.pasteHotkey.appKitModifierMask
        pasteItem.target = self
        menu.addItem(pasteItem)

        menu.addItem(.separator())

        let togglePinsTitle = pinsHidden ? "显示全部贴图" : "隐藏全部贴图"
        let togglePinsItem = NSMenuItem(
            title: togglePinsTitle,
            action: #selector(menuTogglePins),
            keyEquivalent: preferences.togglePinsHotkey.appKitKeyEquivalent
        )
        togglePinsItem.keyEquivalentModifierMask = preferences.togglePinsHotkey.appKitModifierMask
        togglePinsItem.target = self
        togglePinsItem.isEnabled = !pinControllers.isEmpty
        menu.addItem(togglePinsItem)

        let restoreMouseItem = NSMenuItem(title: "恢复所有贴图鼠标交互", action: #selector(menuDisableAllClickThrough), keyEquivalent: "")
        restoreMouseItem.target = self
        restoreMouseItem.isEnabled = !pinControllers.isEmpty
        menu.addItem(restoreMouseItem)

        let closeAllPinsItem = NSMenuItem(title: "关闭全部贴图（\(pinControllers.count)）", action: #selector(menuCloseAllPins), keyEquivalent: "")
        closeAllPinsItem.target = self
        closeAllPinsItem.isEnabled = !pinControllers.isEmpty
        menu.addItem(closeAllPinsItem)

        let historyEntries = historyStore.entries
        if !historyEntries.isEmpty {
            menu.addItem(.separator())
            let historyRoot = NSMenuItem(title: "最近截图（\(historyEntries.count)）", action: nil, keyEquivalent: "")
            let historySubmenu = NSMenu(title: "最近截图")
            for (index, entry) in historyEntries.enumerated() {
                let sizeLabel = ByteCountFormatter.string(fromByteCount: Int64(entry.byteSize), countStyle: .file)
                let entryTitle = "#\(index + 1) · \(entry.pixelWidth) × \(entry.pixelHeight) px · \(sizeLabel)（点击贴图）"
                let entryItem = NSMenuItem(title: entryTitle, action: #selector(menuPinHistoryItem(_:)), keyEquivalent: "")
                entryItem.target = self
                entryItem.tag = index
                historySubmenu.addItem(entryItem)
            }
            historySubmenu.addItem(.separator())
            let totalSizeLabel = ByteCountFormatter.string(fromByteCount: Int64(historyStore.totalDiskBytes), countStyle: .file)
            let clearHistoryItem = NSMenuItem(
                title: "清空最近截图缓存（磁盘 \(totalSizeLabel)）",
                action: #selector(menuClearHistory),
                keyEquivalent: ""
            )
            clearHistoryItem.target = self
            historySubmenu.addItem(clearHistoryItem)
            historyRoot.submenu = historySubmenu
            menu.addItem(historyRoot)
        }

        menu.addItem(.separator())

        if !captureService.hasScreenCapturePermission() {
            let permissionItem = NSMenuItem(title: "⚠ 授权屏幕录制权限...", action: #selector(menuOpenScreenCaptureSettings), keyEquivalent: "")
            permissionItem.target = self
            menu.addItem(permissionItem)
        }

        let launchState = launchAtLoginManager.currentState()
        let launchTitle = launchState == .requiresApproval ? "开机自动启动（需系统允许）" : "开机自动启动"
        let launchAtLoginItem = NSMenuItem(title: launchTitle, action: #selector(menuToggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self
        launchAtLoginItem.state = launchState == .enabled ? .on : (launchState == .requiresApproval ? .mixed : .off)
        menu.addItem(launchAtLoginItem)

        let preferencesItem = NSMenuItem(title: "偏好设置...", action: #selector(menuOpenPreferences), keyEquivalent: ",")
        preferencesItem.target = self
        menu.addItem(preferencesItem)

        let aboutItem = NSMenuItem(title: "关于 BNPaste", action: #selector(menuOpenAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 BNPaste", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    func startScreenshotCapture() {
        guard !isCaptureInFlight else { return }
        if captureSessionController.isActive {
            return
        }
        guard captureService.hasScreenCapturePermission() else {
            presentScreenCapturePermissionAlert()
            return
        }

        isCaptureInFlight = true
        let excluded = captureSessionController.activeWindowNumbers
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCaptureInFlight = false }
            do {
                let snapshots = try await self.captureService.captureAllDisplays(excludingWindowNumbers: excluded)
                self.captureSessionController.startLiveCapture(
                    snapshots: snapshots,
                    defaultBlankMode: self.preferences.defaultBlankMode
                )
            } catch ScreenCaptureError.permissionDenied {
                self.presentScreenCapturePermissionAlert()
            } catch {
                HUDToastManager.shared.show(message: error.localizedDescription, duration: 2.5)
            }
        }
    }

    func handlePasteAction() {
        if captureSessionController.isActive {
            captureSessionController.pinCurrentSelectionFromHotkey()
            return
        }
        pinFromClipboard()
    }

    func pinFromClipboard() {
        let screen = NSScreen.screens.first(where: { item in item.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        let scale = screen?.backingScaleFactor ?? 2.0

        guard let payload = readClipboardPayload(defaultScaleFactor: scale) else {
            if let latestEntry = historyStore.entries.first,
               let latestImage = historyStore.loadImage(for: latestEntry) {
                spawnPinWindow(for: latestImage, preferredFrame: nil)
                HUDToastManager.shared.show(message: "已重新贴图最近截图")
                return
            }
            HUDToastManager.shared.show(message: "剪贴板中没有可贴图的图片或文字")
            return
        }

        let renderedResult: CompositedImageResult?
        switch payload {
        case .image(let cgImage, let pointSize, let scaleFactor):
            renderedResult = CompositedImageResult(cgImage: cgImage, pointSize: pointSize, scaleFactor: scaleFactor)
        case .color(let color):
            renderedResult = ClipboardCardRenderer.renderColorCard(color: color, scaleFactor: scale)
        case .text(let text):
            renderedResult = ClipboardCardRenderer.renderTextCard(text: text, scaleFactor: scale)
        }

        guard let result = renderedResult else {
            HUDToastManager.shared.show(message: "无法渲染剪贴板内容")
            return
        }
        spawnPinWindow(for: result, preferredFrame: nil)
    }

    private func spawnPinWindow(for result: CompositedImageResult, preferredFrame: CGRect?) {
        let targetFrame: CGRect
        if let explicitFrame = preferredFrame {
            targetFrame = explicitFrame
        } else {
            let mousePoint = NSEvent.mouseLocation
            let hostScreen = NSScreen.screens.first(where: { screen in screen.frame.contains(mousePoint) }) ?? NSScreen.main
            let visible = hostScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            let maxInitialWidth = visible.width * 0.85
            let maxInitialHeight = visible.height * 0.85
            let fitScale = min(
                1.0,
                min(maxInitialWidth / max(1, result.pointSize.width), maxInitialHeight / max(1, result.pointSize.height))
            )
            let displaySize = CGSize(
                width: max(32, (result.pointSize.width * fitScale).rounded()),
                height: max(32, (result.pointSize.height * fitScale).rounded())
            )
            targetFrame = PinTransformState.centeredFrame(
                ofSize: displaySize,
                aroundAnchor: mousePoint,
                clampedTo: visible
            )
        }

        let controller = PinWindowController(
            imageResult: result,
            initialFrame: targetFrame,
            delegate: self
        )
        pinControllers.append(controller)
        pinsHidden = false
        controller.show()
        rebuildMenu()
    }

    private func toggleAllPinsVisibility() {
        guard !pinControllers.isEmpty else {
            HUDToastManager.shared.show(message: "当前没有贴图窗口")
            return
        }
        pinsHidden.toggle()
        for controller in pinControllers {
            if pinsHidden {
                controller.hide()
            } else {
                controller.show()
            }
        }
        rebuildMenu()
        HUDToastManager.shared.show(message: pinsHidden ? "已隐藏全部贴图" : "已显示全部贴图")
    }

    @discardableResult
    private func copyImageToClipboard(_ result: CompositedImageResult) -> Data? {
        var encodedPNG: Data?
        autoreleasepool {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()

            let item = NSPasteboardItem()
            if let pngData = ImageCompositor.encodePNGData(from: result.cgImage, scaleFactor: result.scaleFactor) {
                encodedPNG = pngData
                item.setData(pngData, forType: .png)
            }
            let bitmapRep = NSBitmapImageRep(cgImage: result.cgImage)
            bitmapRep.size = result.pointSize
            if let tiffData = bitmapRep.tiffRepresentation {
                item.setData(tiffData, forType: .tiff)
            }
            pasteboard.writeObjects([item])
        }
        return encodedPNG
    }

    private func readClipboardPayload(defaultScaleFactor: CGFloat) -> PastedPayload? {
        let pasteboard = NSPasteboard.general

        if let pngData = pasteboard.data(forType: .png),
           let decoded = decodeImageData(pngData, fallbackScale: defaultScaleFactor) {
            return decoded
        }

        if let tiffData = pasteboard.data(forType: .tiff),
           let decoded = decodeImageData(tiffData, fallbackScale: defaultScaleFactor) {
            return decoded
        }

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            for fileURL in urls {
                if let fileData = try? Data(contentsOf: fileURL),
                   let decoded = decodeImageData(fileData, fallbackScale: defaultScaleFactor) {
                    return decoded
                }
            }
        }

        if let nsImages = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let firstImage = nsImages.first {
            var proposedRect = CGRect(origin: .zero, size: firstImage.size)
            if let cgImage = firstImage.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) {
                let inferredScale = max(1.0, CGFloat(cgImage.width) / max(1.0, firstImage.size.width))
                return .image(cgImage: cgImage, pointSize: firstImage.size, scaleFactor: inferredScale)
            }
        }

        if let rawText = pasteboard.string(forType: .string) {
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if let parsedColor = RGBAColor.parseHex(trimmed) {
                    return .color(parsedColor)
                }
                return .text(trimmed)
            }
        }

        return nil
    }

    private func decodeImageData(_ data: Data, fallbackScale: CGFloat) -> PastedPayload? {
        guard let bitmapRep = NSBitmapImageRep(data: data),
              let cgImage = bitmapRep.cgImage else {
            return nil
        }
        let pixelWidth = CGFloat(cgImage.width)
        let pixelHeight = CGFloat(cgImage.height)
        let repSize = bitmapRep.size
        let effectiveScale: CGFloat
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let dpiWidth = properties[kCGImagePropertyDPIWidth] as? Double,
           dpiWidth > 10 {
            effectiveScale = max(1.0, CGFloat(dpiWidth / 72.0))
        } else if repSize.width > 0 && abs(pixelWidth / repSize.width - 1.0) > 0.05 {
            effectiveScale = max(1.0, pixelWidth / repSize.width)
        } else {
            _ = fallbackScale
            effectiveScale = 1.0
        }
        let pointSize = CGSize(
            width: (pixelWidth / effectiveScale).rounded(),
            height: (pixelHeight / effectiveScale).rounded()
        )
        return .image(cgImage: cgImage, pointSize: pointSize, scaleFactor: effectiveScale)
    }

    private func recordCaptureHistory(_ result: CompositedImageResult, preEncodedPNGData: Data? = nil) {
        _ = historyStore.record(imageResult: result, preEncodedPNGData: preEncodedPNGData)
        rebuildMenu()
    }

    private func saveImageWithPanel(_ result: CompositedImageResult) {
        guard let pngData = ImageCompositor.encodePNGData(from: result.cgImage, scaleFactor: result.scaleFactor) else {
            HUDToastManager.shared.show(message: "导出 PNG 失败")
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "BNPaste-\(formatter.string(from: Date())).png"
        if panel.runModal() == .OK, let targetURL = panel.url {
            do {
                try pngData.write(to: targetURL)
                HUDToastManager.shared.show(message: "已保存至 \(targetURL.lastPathComponent)")
            } catch {
                HUDToastManager.shared.show(message: "保存失败：\(error.localizedDescription)", duration: 2.5)
            }
        }
    }

    private func presentScreenCapturePermissionAlert() {
        _ = captureService.requestScreenCapturePermission()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "需要“屏幕录制”权限"
        alert.informativeText = "BNPaste 需要 macOS 屏幕录制权限才能截取屏幕内容。\n\n请在「系统设置 -> 隐私与安全性 -> 录屏与系统录音」中勾选 BNPaste 并重启应用。\n\n如果列表里已显示勾选但仍提示无权限（通常由覆盖旧版引起），请选中 BNPaste 点击左下角「-」删除旧条目，再点击「+」重新添加后重启。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn {
            captureService.openScreenCaptureSystemSettings()
        }
        rebuildMenu()
    }

    func captureSessionDidFinishCopy(_ result: CompositedImageResult) {
        let pngData = copyImageToClipboard(result)
        recordCaptureHistory(result, preEncodedPNGData: pngData)
        HUDToastManager.shared.show(message: "已复制到剪贴板，可直接 ⌘V 粘贴")
    }

    func captureSessionDidFinishPin(_ result: CompositedImageResult, screenFrame: CGRect) {
        var pngData: Data?
        if preferences.copyWhenPinningFromCapture {
            pngData = copyImageToClipboard(result)
        }
        recordCaptureHistory(result, preEncodedPNGData: pngData)
        spawnPinWindow(for: result, preferredFrame: screenFrame)
        HUDToastManager.shared.show(
            message: preferences.copyWhenPinningFromCapture ? "已贴图并复制到剪贴板" : "已贴图到屏幕"
        )
    }

    func captureSessionDidFinishSave(_ result: CompositedImageResult) {
        recordCaptureHistory(result)
        saveImageWithPanel(result)
    }

    func captureSessionDidCopyColorHex(_ hexString: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(hexString, forType: .string)
        HUDToastManager.shared.show(message: "已复制色值 \(hexString)")
    }

    func captureSessionDidCancel() {}

    func pinWindowDidRequestCopy(_ controller: PinWindowController, imageResult: CompositedImageResult) {
        copyImageToClipboard(imageResult)
        HUDToastManager.shared.show(message: "已复制到剪贴板")
    }

    func pinWindowDidRequestSave(_ controller: PinWindowController, imageResult: CompositedImageResult) {
        saveImageWithPanel(imageResult)
    }

    func pinWindowDidRequestReEdit(_ controller: PinWindowController, imageResult: CompositedImageResult) {
        captureSessionController.startImageReEdit(
            imageResult: imageResult,
            defaultBlankMode: preferences.defaultBlankMode
        ) { [weak controller] updatedResult in
            controller?.updateImage(updatedResult)
        }
    }

    func pinWindowDidRequestHideAll(_ controller: PinWindowController) {
        if !pinsHidden {
            toggleAllPinsVisibility()
        }
    }

    func pinWindowDidClose(_ controller: PinWindowController) {
        pinControllers.removeAll { existing in existing.id == controller.id }
        rebuildMenu()
    }

    func pinDoubleClickAction() -> PinDoubleClickAction {
        preferences.pinDoubleClickAction
    }

    func preferencesDidUpdate(_ updated: AppPreferences) {
        preferences = updated
        preferences.save()
        _ = hotKeyManager.registerAll(preferences: preferences)
        rebuildMenu()
    }

    func preferencesCurrentConflictSummary() -> String? {
        hotKeyManager.conflictSummary
    }

    func preferencesHasScreenCapturePermission() -> Bool {
        captureService.hasScreenCapturePermission()
    }

    func preferencesDidRequestOpenSystemSettings() {
        captureService.openScreenCaptureSystemSettings()
    }

    func preferencesLaunchAtLoginState() -> LaunchAtLoginState {
        launchAtLoginManager.currentState()
    }

    func preferencesDidToggleLaunchAtLogin(_ enabled: Bool) -> LaunchAtLoginState {
        applyLaunchAtLogin(enabled: enabled)
    }

    func preferencesDidRequestOpenLoginItemsSettings() {
        launchAtLoginManager.openSystemSettingsLoginItems()
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
        pendingMenuHotKeyAction = nil
        hotKeyManager.suspendForMenuTracking()
        installMenuKeyMonitor()
    }

    func menuDidClose(_ menu: NSMenu) {
        removeMenuKeyMonitor()
        hotKeyManager.resumeAfterMenuTracking()
        if let deferredAction = pendingMenuHotKeyAction {
            pendingMenuHotKeyAction = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    switch deferredAction {
                    case .capture:
                        self.startScreenshotCapture()
                    case .paste:
                        self.handlePasteAction()
                    case .togglePins:
                        self.toggleAllPinsVisibility()
                    }
                }
            }
        }
    }

    private func installMenuKeyMonitor() {
        removeMenuKeyMonitor()
        menuKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if self.preferences.captureHotkey.matches(keyCode: event.keyCode, modifierFlags: flags) {
                self.pendingMenuHotKeyAction = .capture
                self.statusMenu.cancelTrackingWithoutAnimation()
                return nil
            }
            if self.preferences.pasteHotkey.matches(keyCode: event.keyCode, modifierFlags: flags) {
                self.pendingMenuHotKeyAction = .paste
                self.statusMenu.cancelTrackingWithoutAnimation()
                return nil
            }
            if self.preferences.togglePinsHotkey.matches(keyCode: event.keyCode, modifierFlags: flags) {
                self.pendingMenuHotKeyAction = .togglePins
                self.statusMenu.cancelTrackingWithoutAnimation()
                return nil
            }
            return event
        }
    }

    private func removeMenuKeyMonitor() {
        if let monitor = menuKeyMonitor {
            NSEvent.removeMonitor(monitor)
            menuKeyMonitor = nil
        }
    }

    private func applyLaunchAtLogin(enabled: Bool) -> LaunchAtLoginState {
        do {
            let nextState = try launchAtLoginManager.setEnabled(enabled)
            rebuildMenu()
            switch nextState {
            case .enabled:
                HUDToastManager.shared.show(message: "已开启开机自动启动")
            case .requiresApproval:
                HUDToastManager.shared.show(message: "请在系统设置「登录项与扩展」中允许 BNPaste", duration: 2.4)
            case .disabled:
                HUDToastManager.shared.show(message: "已关闭开机自动启动")
            }
            return nextState
        } catch {
            rebuildMenu()
            HUDToastManager.shared.show(message: "设置开机启动失败：\(error.localizedDescription)", duration: 2.6)
            return launchAtLoginManager.currentState()
        }
    }

    @objc private func menuStartCapture() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            MainActor.assumeIsolated {
                self?.startScreenshotCapture()
            }
        }
    }

    @objc private func menuPasteFromClipboard() {
        pinFromClipboard()
    }

    @objc private func menuTogglePins() {
        toggleAllPinsVisibility()
    }

    @objc private func menuDisableAllClickThrough() {
        for controller in pinControllers {
            controller.setClickThrough(false)
        }
        HUDToastManager.shared.show(message: "已恢复所有贴图鼠标交互")
    }

    @objc private func menuCloseAllPins() {
        let existing = pinControllers
        for controller in existing {
            controller.close()
        }
        pinControllers.removeAll()
        rebuildMenu()
    }

    @objc private func menuPinHistoryItem(_ sender: NSMenuItem) {
        let index = sender.tag
        let historyEntries = historyStore.entries
        guard index >= 0 && index < historyEntries.count else { return }
        guard let selected = historyStore.loadImage(for: historyEntries[index]) else {
            HUDToastManager.shared.show(message: "历史截图文件已失效")
            return
        }
        copyImageToClipboard(selected)
        spawnPinWindow(for: selected, preferredFrame: nil)
    }

    @objc private func menuClearHistory() {
        historyStore.clearAll()
        rebuildMenu()
        HUDToastManager.shared.show(message: "已清空最近截图缓存")
    }

    @objc private func menuOpenScreenCaptureSettings() {
        presentScreenCapturePermissionAlert()
    }

    @objc private func menuToggleLaunchAtLogin() {
        let current = launchAtLoginManager.currentState()
        if current == .requiresApproval {
            launchAtLoginManager.openSystemSettingsLoginItems()
            return
        }
        let shouldEnable = current != .enabled
        _ = applyLaunchAtLogin(enabled: shouldEnable)
        preferencesWindowController?.refreshStatusLabels()
    }

    @objc private func menuOpenPreferences() {
        if preferencesWindowController == nil {
            preferencesWindowController = PreferencesWindowController(preferences: preferences, delegate: self)
        }
        preferencesWindowController?.show(with: preferences)
    }

    @objc private func menuOpenAbout() {
        if aboutWindowController == nil {
            let aboutInfo = AppAboutInfo.from(infoDictionary: Bundle.main.infoDictionary)
            aboutWindowController = AboutWindowController(aboutInfo: aboutInfo)
        }
        aboutWindowController?.show()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
