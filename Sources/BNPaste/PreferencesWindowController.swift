import AppKit
import BNPasteCore
import Carbon
import Foundation

@MainActor
protocol PreferencesWindowDelegate: AnyObject {
    func preferencesDidUpdate(_ preferences: AppPreferences)
    func preferencesCurrentConflictSummary() -> String?
    func preferencesHasScreenCapturePermission() -> Bool
    func preferencesDidRequestOpenSystemSettings()
    func preferencesLaunchAtLoginState() -> LaunchAtLoginState
    func preferencesDidToggleLaunchAtLogin(_ enabled: Bool) -> LaunchAtLoginState
    func preferencesDidRequestOpenLoginItemsSettings()
}

@MainActor
private final class KeyRecorderButton: NSButton {
    var keyCombo: KeyCombo {
        didSet { updateTitle() }
    }
    var onComboCaptured: ((KeyCombo) -> Void)?
    private var isRecording = false
    private var keyMonitor: Any?

    init(combo: KeyCombo) {
        self.keyCombo = combo
        super.init(frame: CGRect(x: 0, y: 0, width: 150, height: 28))
        bezelStyle = .rounded
        target = self
        action = #selector(toggleRecording)
        updateTitle()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func stopRecording() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        isRecording = false
        updateTitle()
    }

    private func updateTitle() {
        title = isRecording ? "请按下快捷键..." : keyCombo.displayString
    }

    @objc private func toggleRecording() {
        if isRecording {
            stopRecording()
            return
        }
        isRecording = true
        updateTitle()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 {
                self.stopRecording()
                return nil
            }
            let carbonMods = Self.carbonModifiers(from: event.modifierFlags)
            let captured = KeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            self.keyCombo = captured
            self.stopRecording()
            self.onComboCaptured?(captured)
            return nil
        }
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }
}

@MainActor
final class PreferencesWindowController: NSWindowController {
    weak var preferencesDelegate: PreferencesWindowDelegate?
    private var preferences: AppPreferences

    private var captureRecorder: KeyRecorderButton!
    private var pasteRecorder: KeyRecorderButton!
    private var togglePinsRecorder: KeyRecorderButton!
    private var conflictStatusLabel: NSTextField!
    private var blankModePopup: NSPopUpButton!
    private var pinDoubleClickPopup: NSPopUpButton!
    private var copyOnPinCheckbox: NSButton!
    private var launchAtLoginCheckbox: NSButton!
    private var launchAtLoginHintLabel: NSTextField!
    private var openLoginItemsButton: NSButton!
    private var permissionStatusLabel: NSTextField!

    init(preferences: AppPreferences, delegate: PreferencesWindowDelegate) {
        self.preferences = preferences
        self.preferencesDelegate = delegate

        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 490, height: 472),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "BNPaste 偏好设置"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildUI()
        refreshStatusLabels()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show(with latestPreferences: AppPreferences) {
        preferences = latestPreferences
        syncControls()
        refreshStatusLabels()
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func refreshStatusLabels() {
        if let conflict = preferencesDelegate?.preferencesCurrentConflictSummary() {
            conflictStatusLabel.stringValue = "⚠ " + conflict
            conflictStatusLabel.textColor = .systemOrange
        } else {
            conflictStatusLabel.stringValue = "✓ 全局快捷键已生效（MacBook 若默认调亮度可按 Fn+F1/F3，或在系统键盘设置开启标准功能键）"
            conflictStatusLabel.textColor = .secondaryLabelColor
        }

        let hasPermission = preferencesDelegate?.preferencesHasScreenCapturePermission() ?? false
        if hasPermission {
            permissionStatusLabel.stringValue = "✓ 已授权屏幕录制权限"
            permissionStatusLabel.textColor = .systemGreen
        } else {
            permissionStatusLabel.stringValue = "⚠ 未授权屏幕录制权限（若已勾选仍无效，请先在系统设置点“-”删除旧条目再重新添加并重启）"
            permissionStatusLabel.textColor = .systemOrange
        }

        let launchState = preferencesDelegate?.preferencesLaunchAtLoginState() ?? .disabled
        launchAtLoginCheckbox.state = launchState.isOn ? .on : .off
        switch launchState {
        case .enabled:
            launchAtLoginHintLabel.stringValue = "✓ 已添加到系统登录项，开机后将自动驻留菜单栏"
            launchAtLoginHintLabel.textColor = .secondaryLabelColor
            openLoginItemsButton.isHidden = true
        case .requiresApproval:
            launchAtLoginHintLabel.stringValue = "⚠ 需在系统设置「登录项与扩展」中允许 BNPaste"
            launchAtLoginHintLabel.textColor = .systemOrange
            openLoginItemsButton.isHidden = false
        case .disabled:
            launchAtLoginHintLabel.stringValue = ""
            openLoginItemsButton.isHidden = true
        }
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }
        let rootStack = NSStackView()
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 14
        rootStack.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 20, right: 22)
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor),
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            rootStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        rootStack.addArrangedSubview(makeSectionHeader("全局快捷键"))

        captureRecorder = KeyRecorderButton(combo: preferences.captureHotkey)
        captureRecorder.onComboCaptured = { [weak self] combo in
            guard let self else { return }
            self.preferences.captureHotkey = combo
            self.emitUpdate()
        }
        rootStack.addArrangedSubview(makeLabeledRow("开始截图：", control: captureRecorder))

        pasteRecorder = KeyRecorderButton(combo: preferences.pasteHotkey)
        pasteRecorder.onComboCaptured = { [weak self] combo in
            guard let self else { return }
            self.preferences.pasteHotkey = combo
            self.emitUpdate()
        }
        rootStack.addArrangedSubview(makeLabeledRow("贴图到屏幕 (Paste)：", control: pasteRecorder))

        togglePinsRecorder = KeyRecorderButton(combo: preferences.togglePinsHotkey)
        togglePinsRecorder.onComboCaptured = { [weak self] combo in
            guard let self else { return }
            self.preferences.togglePinsHotkey = combo
            self.emitUpdate()
        }
        let resetButton = NSButton(title: "恢复默认 (F1 / F3)", target: self, action: #selector(handleResetHotkeys))
        resetButton.bezelStyle = .rounded
        let toggleRow = makeLabeledRow("隐藏/显示全部贴图：", control: togglePinsRecorder, trailing: resetButton)
        rootStack.addArrangedSubview(toggleRow)

        conflictStatusLabel = NSTextField(wrappingLabelWithString: "")
        conflictStatusLabel.font = NSFont.systemFont(ofSize: 11.5)
        conflictStatusLabel.preferredMaxLayoutWidth = 440
        rootStack.addArrangedSubview(conflictStatusLabel)

        rootStack.addArrangedSubview(makeSeparator())
        rootStack.addArrangedSubview(makeSectionHeader("截图与贴图行为"))

        blankModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for mode in BlankCoverMode.allCases {
            blankModePopup.addItem(withTitle: mode.displayTitle)
        }
        blankModePopup.target = self
        blankModePopup.action = #selector(handleBlankModeChanged)
        rootStack.addArrangedSubview(makeLabeledRow("默认空白抹除模式：", control: blankModePopup))

        pinDoubleClickPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for action in PinDoubleClickAction.allCases {
            pinDoubleClickPopup.addItem(withTitle: action.displayTitle)
        }
        pinDoubleClickPopup.target = self
        pinDoubleClickPopup.action = #selector(handlePinDoubleClickChanged)
        rootStack.addArrangedSubview(makeLabeledRow("双击桌面贴图时：", control: pinDoubleClickPopup))

        copyOnPinCheckbox = NSButton(
            checkboxWithTitle: "截图界面按贴图键 (F3) 时，同时复制图片到剪贴板",
            target: self,
            action: #selector(handleCopyOnPinToggled)
        )
        rootStack.addArrangedSubview(copyOnPinCheckbox)

        launchAtLoginCheckbox = NSButton(
            checkboxWithTitle: "开机自动启动 BNPaste",
            target: self,
            action: #selector(handleLaunchAtLoginToggled)
        )
        openLoginItemsButton = NSButton(
            title: "打开登录项设置",
            target: self,
            action: #selector(handleOpenLoginItemsSettings)
        )
        openLoginItemsButton.bezelStyle = .rounded
        openLoginItemsButton.isHidden = true

        let launchRow = NSStackView(views: [launchAtLoginCheckbox, openLoginItemsButton])
        launchRow.orientation = .horizontal
        launchRow.alignment = .centerY
        launchRow.spacing = 10
        rootStack.addArrangedSubview(launchRow)

        launchAtLoginHintLabel = NSTextField(wrappingLabelWithString: "")
        launchAtLoginHintLabel.font = NSFont.systemFont(ofSize: 11.5)
        launchAtLoginHintLabel.preferredMaxLayoutWidth = 440
        rootStack.addArrangedSubview(launchAtLoginHintLabel)

        rootStack.addArrangedSubview(makeSeparator())
        rootStack.addArrangedSubview(makeSectionHeader("系统权限"))

        permissionStatusLabel = NSTextField(wrappingLabelWithString: "")
        permissionStatusLabel.font = NSFont.systemFont(ofSize: 12)
        permissionStatusLabel.preferredMaxLayoutWidth = 440
        rootStack.addArrangedSubview(permissionStatusLabel)

        let openSettingsButton = NSButton(
            title: "打开屏幕录制设置",
            target: self,
            action: #selector(handleOpenSystemSettings)
        )
        openSettingsButton.bezelStyle = .rounded
        let refreshButton = NSButton(
            title: "刷新状态",
            target: self,
            action: #selector(handleRefreshPermissions)
        )
        refreshButton.bezelStyle = .rounded

        let permActions = NSStackView(views: [openSettingsButton, refreshButton])
        permActions.orientation = .horizontal
        permActions.spacing = 10
        rootStack.addArrangedSubview(permActions)

        syncControls()
    }

    private func syncControls() {
        captureRecorder.keyCombo = preferences.captureHotkey
        pasteRecorder.keyCombo = preferences.pasteHotkey
        togglePinsRecorder.keyCombo = preferences.togglePinsHotkey
        if let modeIndex = BlankCoverMode.allCases.firstIndex(of: preferences.defaultBlankMode) {
            blankModePopup.selectItem(at: modeIndex)
        }
        if let actionIndex = PinDoubleClickAction.allCases.firstIndex(of: preferences.pinDoubleClickAction) {
            pinDoubleClickPopup.selectItem(at: actionIndex)
        }
        copyOnPinCheckbox.state = preferences.copyWhenPinningFromCapture ? .on : .off
    }

    private func emitUpdate() {
        preferencesDelegate?.preferencesDidUpdate(preferences)
        refreshStatusLabels()
    }

    private func makeSectionHeader(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        return label
    }

    private func makeSeparator() -> NSBox {
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.widthAnchor.constraint(equalToConstant: 446).isActive = true
        return line
    }

    private func makeLabeledRow(_ title: String, control: NSView, trailing: NSView? = nil) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: 12.5)
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 148).isActive = true

        var views: [NSView] = [label, control]
        if let extra = trailing {
            views.append(extra)
        }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        return row
    }

    @objc private func handleResetHotkeys() {
        captureRecorder.stopRecording()
        pasteRecorder.stopRecording()
        togglePinsRecorder.stopRecording()
        preferences.captureHotkey = .defaultCapture
        preferences.pasteHotkey = .defaultPaste
        preferences.togglePinsHotkey = .defaultTogglePins
        syncControls()
        emitUpdate()
    }

    @objc private func handleBlankModeChanged() {
        let index = blankModePopup.indexOfSelectedItem
        if index >= 0 && index < BlankCoverMode.allCases.count {
            preferences.defaultBlankMode = BlankCoverMode.allCases[index]
            emitUpdate()
        }
    }

    @objc private func handlePinDoubleClickChanged() {
        let index = pinDoubleClickPopup.indexOfSelectedItem
        if index >= 0 && index < PinDoubleClickAction.allCases.count {
            preferences.pinDoubleClickAction = PinDoubleClickAction.allCases[index]
            emitUpdate()
        }
    }

    @objc private func handleCopyOnPinToggled() {
        preferences.copyWhenPinningFromCapture = copyOnPinCheckbox.state == .on
        emitUpdate()
    }

    @objc private func handleLaunchAtLoginToggled() {
        let desiredEnabled = launchAtLoginCheckbox.state == .on
        _ = preferencesDelegate?.preferencesDidToggleLaunchAtLogin(desiredEnabled)
        refreshStatusLabels()
    }

    @objc private func handleOpenLoginItemsSettings() {
        preferencesDelegate?.preferencesDidRequestOpenLoginItemsSettings()
    }

    @objc private func handleOpenSystemSettings() {
        preferencesDelegate?.preferencesDidRequestOpenSystemSettings()
    }

    @objc private func handleRefreshPermissions() {
        refreshStatusLabels()
    }
}
