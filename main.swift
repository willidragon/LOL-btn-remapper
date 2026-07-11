import Cocoa
import ApplicationServices

// MARK: - Globals

var mb4IsHeld = false
var remapEnabled = true
var eventTap: CFMachPort?
var runLoopSource: CFRunLoopSource?
weak var delegate: AppDelegate?

// MARK: - Synthetic Event Tag (prevents re-entrant event loops)
// Every event we post ourselves gets this stamp so our tap can skip it.
let kSyntheticTag: Int64 = 0x4C4F4C // "LOL"

// MARK: - Event Tap Callback

let eventTapCallback: CGEventTapCallBack = { proxy, type, event, userInfo in

    // Skip events we generated ourselves (prevents infinite re-entry)
    if event.getIntegerValueField(.eventSourceUserData) == kSyntheticTag {
        return Unmanaged.passRetained(event)
    }

    // Track MB4 (button index 3) hold state
    if type == .otherMouseDown {
        if event.getIntegerValueField(.mouseEventButtonNumber) == 3 { mb4IsHeld = true }
    } else if type == .otherMouseUp {
        if event.getIntegerValueField(.mouseEventButtonNumber) == 3 { mb4IsHeld = false }
    }

    // If remapping is disabled or MB4 is held, pass event through unchanged
    guard remapEnabled && !mb4IsHeld else {
        return Unmanaged.passRetained(event)
    }

    let location = event.location

    // Helper: post a stamped synthetic event
    func post(_ mouseType: CGEventType, button: CGMouseButton) {
        if let synth = CGEvent(mouseEventSource: nil,
                                mouseType: mouseType,
                                mouseCursorPosition: location,
                                mouseButton: button) {
            synth.setIntegerValueField(.eventSourceUserData, value: kSyntheticTag)
            synth.post(tap: .cghidEventTap)
        }
    }

    // Left → Middle (suppress original left event, post middle instead)
    switch type {
    case .leftMouseDown:    post(.otherMouseDown,    button: .center); return nil
    case .leftMouseUp:      post(.otherMouseUp,      button: .center); return nil
    case .leftMouseDragged: post(.otherMouseDragged, button: .center); return nil
    default: break
    }

    return Unmanaged.passRetained(event)
}

// MARK: - AppDelegate

class AppDelegate: NSObject, NSApplicationDelegate {

    var statusItem: NSStatusItem!
    var enableMenuItem: NSMenuItem!
    var permissionMenuItem: NSMenuItem!
    var statusMenuItem: NSMenuItem!
    var permissionCheckTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        delegate = self
        NSApp.setActivationPolicy(.accessory) // No Dock icon

        setupStatusBar()
        setupEventTap()

        // Periodically re-check accessibility permission
        permissionCheckTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.updateMenuState()
        }
    }

    // MARK: - Status Bar Setup

    func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.title = "🖱️"
            button.toolTip = "LoL Mouse Aid"
        }

        let menu = NSMenu()

        // App Title (non-clickable)
        let titleItem = NSMenuItem(title: "LoL Mouse Aid", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        menu.addItem(NSMenuItem.separator())

        // Status line
        statusMenuItem = NSMenuItem(title: "Status: Active", action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        menu.addItem(NSMenuItem.separator())

        // Enable / Disable toggle
        enableMenuItem = NSMenuItem(title: "Mouse Aid Enabled", action: #selector(toggleRemap), keyEquivalent: "")
        enableMenuItem.target = self
        enableMenuItem.state = .on
        menu.addItem(enableMenuItem)

        // Info line about MB4
        let mb4Item = NSMenuItem(title: "Hold MB4 to temporarily restore left click", action: nil, keyEquivalent: "")
        mb4Item.isEnabled = false
        menu.addItem(mb4Item)

        menu.addItem(NSMenuItem.separator())

        // Grant Permission (only shown when needed)
        permissionMenuItem = NSMenuItem(title: "⚠️ Grant Accessibility Permission…", action: #selector(openAccessibilityPrefs), keyEquivalent: "")
        permissionMenuItem.target = self
        permissionMenuItem.isHidden = true
        menu.addItem(permissionMenuItem)

        menu.addItem(NSMenuItem.separator())

        // Quit
        let quitItem = NSMenuItem(title: "Quit LoL Mouse Aid", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
        updateMenuState()
    }

    // MARK: - Event Tap

    func setupEventTap() {
        guard hasAccessibilityPermission() else {
            updateMenuState()
            return
        }

        let eventMask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue)    |
            (1 << CGEventType.leftMouseUp.rawValue)      |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue)   | // needed for MB4 tracking
            (1 << CGEventType.otherMouseUp.rawValue)       // needed for MB4 tracking

        eventTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: nil
        )

        guard let tap = eventTap else {
            updateMenuState()
            return
        }

        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func tearDownEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), src, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    // MARK: - Actions

    @objc func toggleRemap() {
        remapEnabled.toggle()
        enableMenuItem.state = remapEnabled ? .on : .off
        updateMenuState()
    }

    @objc func openAccessibilityPrefs() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        NSWorkspace.shared.open(url)
    }

    // MARK: - Permission + State

    func hasAccessibilityPermission() -> Bool {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as NSString: false]
        return AXIsProcessTrustedWithOptions(options)
    }

    func updateMenuState() {
        let hasPerm = hasAccessibilityPermission()

        // Set up event tap if we just got permission
        if hasPerm && eventTap == nil {
            setupEventTap()
        }

        permissionMenuItem.isHidden = hasPerm

        if !hasPerm {
            statusMenuItem.title = "Status: ⚠️ No Accessibility Permission"
            statusItem.button?.title = "⚠️"
        } else if !remapEnabled {
            statusMenuItem.title = "Status: Paused (Disabled)"
            statusItem.button?.title = "⏸️"
        } else if mb4IsHeld {
            statusMenuItem.title = "Status: MB4 Held – Left click restored"
            statusItem.button?.title = "🖱️"
        } else {
            statusMenuItem.title = "Status: Active – LMB → MB3"
            statusItem.button?.title = "🖱️"
        }
    }
}

// MARK: - Entry Point

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
