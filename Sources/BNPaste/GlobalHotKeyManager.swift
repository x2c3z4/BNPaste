import BNPasteCore
import Carbon
import Foundation

enum HotKeyAction: UInt32, CaseIterable, Sendable {
    case capture = 1
    case paste = 2
    case togglePins = 3
}

struct HotKeyRegistrationStatus {
    let action: HotKeyAction
    let combo: KeyCombo
    let registered: Bool
    let statusCode: OSStatus
}

@MainActor
final class GlobalHotKeyManager {
    private static let signature: OSType = 0x424E5053
    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [HotKeyAction: EventHotKeyRef] = [:]
    private var callbacks: [HotKeyAction: () -> Void] = [:]
    private(set) var registrationStatuses: [HotKeyAction: HotKeyRegistrationStatus] = [:]
    private var lastRegisteredPreferences: AppPreferences?
    private var isSuspendedForMenu = false

    init() {
        installEventHandler()
    }

    func setHandler(for action: HotKeyAction, handler: @escaping () -> Void) {
        callbacks[action] = handler
    }

    @discardableResult
    func registerAll(preferences: AppPreferences) -> [HotKeyRegistrationStatus] {
        lastRegisteredPreferences = preferences
        isSuspendedForMenu = false
        unregisterAll()
        let pairs: [(HotKeyAction, KeyCombo)] = [
            (.capture, preferences.captureHotkey),
            (.paste, preferences.pasteHotkey),
            (.togglePins, preferences.togglePinsHotkey)
        ]
        var results: [HotKeyRegistrationStatus] = []
        for (action, combo) in pairs {
            let result = register(action: action, combo: combo)
            registrationStatuses[action] = result
            results.append(result)
        }
        return results
    }

    func unregisterAll() {
        for hotKeyRef in hotKeyRefs.values {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRefs.removeAll()
        registrationStatuses.removeAll()
    }

    func suspendForMenuTracking() {
        guard !isSuspendedForMenu else { return }
        isSuspendedForMenu = true
        for hotKeyRef in hotKeyRefs.values {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRefs.removeAll()
    }

    func resumeAfterMenuTracking() {
        guard isSuspendedForMenu else { return }
        isSuspendedForMenu = false
        guard let savedPreferences = lastRegisteredPreferences else { return }
        _ = registerAll(preferences: savedPreferences)
    }

    var conflictSummary: String? {
        let failed = registrationStatuses.values.filter { item in !item.registered }
        guard !failed.isEmpty else { return nil }
        let labels = failed.map { item in item.combo.displayString }.sorted().joined(separator: "、")
        return "快捷键 \(labels) 已被其他应用占用（如 Snipaste）"
    }

    private func register(action: HotKeyAction, combo: KeyCombo) -> HotKeyRegistrationStatus {
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status == noErr, let createdRef = hotKeyRef {
            hotKeyRefs[action] = createdRef
            return HotKeyRegistrationStatus(action: action, combo: combo, registered: true, statusCode: status)
        }
        return HotKeyRegistrationStatus(action: action, combo: combo, registered: false, statusCode: status)
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, pointer -> OSStatus in
                guard let eventRef, let pointer else {
                    return OSStatus(eventNotHandledErr)
                }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else {
                    return status
                }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(pointer).takeUnretainedValue()
                let rawAction = hotKeyID.id
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        manager.dispatchHotKey(rawID: rawAction)
                    }
                }
                return noErr
            },
            1,
            &eventSpec,
            userData,
            &eventHandlerRef
        )
    }

    private func dispatchHotKey(rawID: UInt32) {
        guard let action = HotKeyAction(rawValue: rawID) else { return }
        callbacks[action]?()
    }
}
