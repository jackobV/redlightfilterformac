import AppKit
import Carbon
import QuartzCore
import ServiceManagement
import SwiftUI

final class FilterModel: ObservableObject {
    static let shared = FilterModel()

    private enum Keys {
        static let isOn = "isOn"
        static let strength = "strength"
        static let brightness = "brightness"
        static let schedule = "scheduleEnabled"
        static let start = "startMinutes"
        static let end = "endMinutes"
        static let dimBacklight = "dimBacklight"
        static let savedBacklight = "savedBacklight"
    }

    /// Lowest backlight level RedNight will set, equal to the lowest step of
    /// the brightness keys. Dimming beyond this is done with gamma instead,
    /// so the screen never goes fully dark.
    private static let minBacklight = 1.0 / 16.0

    /// When false, the model never touches the display, timers, hotkey or
    /// saved settings. Used to render screenshots of the UI.
    private let live: Bool
    private let defaults = UserDefaults.standard
    private let gamma = GammaController()
    private let backlight = BacklightController()
    private var hotKey: HotKey?
    private var sigtermSource: DispatchSourceSignal?

    // MARK: Published state

    @Published private(set) var isOn: Bool

    /// 0.3...1 — how much green/blue is removed. 1 = pure red.
    @Published var strength: Double {
        didSet { save(strength, Keys.strength); reapplyIfActive() }
    }

    /// 0.1...1 — brightness while the filter is on, relative to your normal
    /// brightness. Uses the backlight where possible, gamma beyond that.
    @Published var brightness: Double {
        didSet { save(brightness, Keys.brightness); reapplyIfActive() }
    }

    /// Dim the hardware backlight (reduces glow) instead of only darkening pixels.
    @Published var dimBacklight: Bool {
        didSet {
            save(dimBacklight, Keys.dimBacklight)
            if !dimBacklight { restoreBacklight() }
            reapplyIfActive()
        }
    }

    /// Whether any connected display supports backlight control.
    @Published private(set) var backlightAvailable = false

    @Published var scheduleEnabled: Bool {
        didSet { save(scheduleEnabled, Keys.schedule); syncWithSchedule() }
    }

    /// Minutes since midnight.
    @Published var startMinutes: Int {
        didSet { save(startMinutes, Keys.start); syncWithSchedule() }
    }

    @Published var endMinutes: Int {
        didSet { save(endMinutes, Keys.end); syncWithSchedule() }
    }

    /// 0 = filter fully off, 1 = filter fully on. Animated for smooth fades.
    @Published private(set) var mix: Double = 0

    /// What is actually on screen right now (accounts for fades).
    var effectiveStrength: Double { strength * mix }
    var effectiveBrightness: Double { 1 - (1 - brightness) * mix }

    // MARK: Internal state

    private var fadeTimer: Timer?
    private var maintenanceTimer: Timer?
    /// Last schedule state seen, so the schedule only acts at its start/end
    /// times and a manual toggle in between is respected.
    private var lastScheduleState: Bool?

    /// Each display's backlight level from before RedNight dimmed it, restored
    /// when the filter turns off. Persisted, so a crash or forced quit while
    /// dimmed is repaired on next launch instead of compounding.
    private var savedBacklight: [CGDirectDisplayID: Double] = [:]
    /// The level RedNight last set per display, to notice brightness-key changes.
    private var lastSetBacklight: [CGDirectDisplayID: Double] = [:]
    /// Connected displays whose backlight RedNight can control.
    private var backlightDisplays: Set<CGDirectDisplayID> = []

    static let shortcutLabel = "⌃⌥⌘R"

    init(live: Bool = true) {
        self.live = live

        defaults.register(defaults: [
            Keys.isOn: false,
            Keys.strength: 1.0,
            Keys.brightness: 0.8,
            Keys.schedule: false,
            Keys.start: 21 * 60,
            Keys.end: 7 * 60,
            Keys.dimBacklight: true,
        ])

        isOn = defaults.bool(forKey: Keys.isOn)
        strength = defaults.double(forKey: Keys.strength)
        brightness = defaults.double(forKey: Keys.brightness)
        scheduleEnabled = defaults.bool(forKey: Keys.schedule)
        startMinutes = defaults.integer(forKey: Keys.start)
        endMinutes = defaults.integer(forKey: Keys.end)
        dimBacklight = defaults.bool(forKey: Keys.dimBacklight)

        guard live else {
            backlightAvailable = true // show the option in screenshots
            return
        }

        refreshBacklightDisplays()
        if let stored = defaults.dictionary(forKey: Keys.savedBacklight) as? [String: Double] {
            for (key, value) in stored {
                if let id = CGDirectDisplayID(key) { savedBacklight[id] = value }
            }
        }

        if scheduleEnabled {
            let inWindow = isInScheduleWindow(Date())
            lastScheduleState = inWindow
            isOn = inWindow
        }

        gamma.restore()
        if isOn {
            fade(to: 1, duration: 1.0)
        } else {
            restoreBacklight() // left dimmed by a crash or forced quit
        }

        observeSystemEvents()

        // `kill`/`pkill` skip applicationWillTerminate; still put the backlight back.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            self?.shutdown()
            exit(0)
        }
        source.resume()
        sigtermSource = source

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        maintenanceTimer = timer

        hotKey = HotKey(keyCode: kVK_ANSI_R, modifiers: cmdKey | optionKey | controlKey) { [weak self] in
            self?.toggle()
        }
    }

    // MARK: Actions

    func setOn(_ on: Bool, fadeDuration: TimeInterval = 0.6) {
        guard on != isOn else { return }
        isOn = on
        save(on, Keys.isOn)
        fade(to: on ? 1 : 0, duration: fadeDuration)
    }

    func toggle() {
        setOn(!isOn)
    }

    func quit() {
        shutdown()
        NSApp.terminate(nil)
    }

    /// Restores normal colors and backlight. Safe to call more than once.
    func shutdown() {
        guard live else { return }
        fadeTimer?.invalidate()
        fadeTimer = nil
        restoreBacklight()
        gamma.restore()
    }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        live && SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard live else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("RedNight: launch at login change failed: \(error)")
        }
        objectWillChange.send()
    }

    // MARK: Schedule

    func isInScheduleWindow(_ date: Date) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if startMinutes == endMinutes { return false }
        if startMinutes < endMinutes {
            return now >= startMinutes && now < endMinutes
        }
        // Window crosses midnight, e.g. 21:00 → 07:00.
        return now >= startMinutes || now < endMinutes
    }

    var statusText: String {
        if scheduleEnabled {
            return isOn
                ? "On · turns off at \(Self.format(endMinutes))"
                : "Off · turns on at \(Self.format(startMinutes))"
        }
        return isOn ? "On" : "Off"
    }

    func timeBinding(_ keyPath: ReferenceWritableKeyPath<FilterModel, Int>) -> Binding<Date> {
        Binding(
            get: { Self.date(fromMinutes: self[keyPath: keyPath]) },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                self[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }

    private func syncWithSchedule() {
        guard live, scheduleEnabled else { lastScheduleState = nil; return }
        let inWindow = isInScheduleWindow(Date())
        lastScheduleState = inWindow
        setOn(inWindow)
    }

    // MARK: Rendering

    private func tick() {
        if scheduleEnabled {
            let inWindow = isInScheduleWindow(Date())
            if inWindow != lastScheduleState {
                lastScheduleState = inWindow
                setOn(inWindow, fadeDuration: 20) // gentle fade like Night Shift
            }
        }
        guard mix > 0, fadeTimer == nil else { return }
        adoptManualBacklightChanges()
        // macOS sometimes resets gamma (sleep/wake, other apps, ColorSync).
        // Re-assert it periodically while active.
        apply()
    }

    /// If the brightness keys (or auto-brightness) changed the backlight while
    /// dimmed, keep the user's choice: scale the level to restore later by the
    /// same ratio instead of fighting the change.
    private func adoptManualBacklightChanges() {
        var changed = false
        for (id, lastSet) in lastSetBacklight {
            guard let current = backlight.brightness(of: id),
                  abs(current - lastSet) > 0.02,
                  let base = savedBacklight[id], lastSet > 0 else { continue }
            savedBacklight[id] = min(1, max(Self.minBacklight, base * current / lastSet))
            lastSetBacklight[id] = current
            changed = true
        }
        if changed { persistSavedBacklight() }
    }

    private func reapplyIfActive() {
        if mix > 0 && fadeTimer == nil { apply() }
    }

    private func apply() {
        guard live else { return }
        if mix <= 0 {
            gamma.restore()
            restoreBacklight()
            return
        }

        let target = effectiveBrightness
        var gammaLevel: [CGDirectDisplayID: Double] = [:]

        if dimBacklight {
            for id in backlightDisplays {
                let base: Double
                if let saved = savedBacklight[id] {
                    base = saved
                } else {
                    guard let current = backlight.brightness(of: id) else { continue }
                    base = current
                    savedBacklight[id] = current
                    persistSavedBacklight()
                }

                // Dim with the backlight first; anything below its floor is
                // done with gamma, so the slider stays smooth all the way down.
                let desired = base * target
                let level = max(desired, min(base, Self.minBacklight))
                if abs((lastSetBacklight[id] ?? -1) - level) > 0.001 {
                    backlight.setBrightness(level, for: id)
                    lastSetBacklight[id] = level
                }
                gammaLevel[id] = level > 0 ? pow(min(1, desired / level), 1 / 2.2) : 1
            }
        }

        gamma.apply(strength: effectiveStrength) { gammaLevel[$0] ?? target }
    }

    private func refreshBacklightDisplays() {
        backlightDisplays = Set(Displays.online().filter { backlight.supports($0) })
        backlightAvailable = !backlightDisplays.isEmpty
    }

    private func restoreBacklight() {
        guard live, !savedBacklight.isEmpty else { return }
        for (id, level) in savedBacklight {
            backlight.setBrightness(level, for: id)
        }
        savedBacklight.removeAll()
        lastSetBacklight.removeAll()
        persistSavedBacklight()
    }

    private func persistSavedBacklight() {
        let dict = Dictionary(uniqueKeysWithValues: savedBacklight.map { (String($0.key), $0.value) })
        save(dict, Keys.savedBacklight)
    }

    private func fade(to target: Double, duration: TimeInterval) {
        fadeTimer?.invalidate()
        fadeTimer = nil

        let from = mix
        guard live, duration > 0, from != target else {
            mix = target
            apply()
            return
        }

        let startTime = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let p = min(1, (CACurrentMediaTime() - startTime) / duration)
            let eased = p * p * (3 - 2 * p) // smoothstep
            self.mix = from + (target - from) * eased
            self.apply()
            if p >= 1 {
                timer.invalidate()
                self.fadeTimer = nil
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    private func observeSystemEvents() {
        // Displays plugged in/out, resolution or arrangement changes.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.refreshBacklightDisplays()
            self.gamma.restore()
            self.gamma.forgetOriginals()
            self.apply()
        }

        // Re-check schedule and re-apply after sleep / display wake.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.tick()
                self?.reapplyIfActive()
            }
        }
    }

    // MARK: Helpers

    private func save(_ value: Any, _ key: String) {
        if live { defaults.set(value, forKey: key) }
    }

    private static func date(fromMinutes m: Int) -> Date {
        Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
    }

    private static func format(_ minutes: Int) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: date(fromMinutes: minutes))
    }
}
