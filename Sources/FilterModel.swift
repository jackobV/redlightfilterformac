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
    }

    /// When false, the model never touches the display, timers, hotkey or
    /// saved settings. Used to render screenshots of the UI.
    private let live: Bool
    private let defaults = UserDefaults.standard
    private let gamma = GammaController()
    private var hotKey: HotKey?

    // MARK: Published state

    @Published private(set) var isOn: Bool

    /// 0.3...1 — how much green/blue is removed. 1 = pure red.
    @Published var strength: Double {
        didSet { save(strength, Keys.strength); reapplyIfActive() }
    }

    /// 0.1...1 — dims the screen further than the brightness keys allow.
    @Published var brightness: Double {
        didSet { save(brightness, Keys.brightness); reapplyIfActive() }
    }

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
        ])

        isOn = defaults.bool(forKey: Keys.isOn)
        strength = defaults.double(forKey: Keys.strength)
        brightness = defaults.double(forKey: Keys.brightness)
        scheduleEnabled = defaults.bool(forKey: Keys.schedule)
        startMinutes = defaults.integer(forKey: Keys.start)
        endMinutes = defaults.integer(forKey: Keys.end)

        guard live else { return }

        if scheduleEnabled {
            let inWindow = isInScheduleWindow(Date())
            lastScheduleState = inWindow
            isOn = inWindow
        }

        gamma.restore()
        if isOn { fade(to: 1, duration: 1.0) }

        observeSystemEvents()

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
        fadeTimer?.invalidate()
        gamma.restore()
        NSApp.terminate(nil)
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
        // macOS sometimes resets gamma (sleep/wake, other apps, ColorSync).
        // Re-assert it periodically while active.
        if mix > 0 && fadeTimer == nil {
            apply()
        }
    }

    private func reapplyIfActive() {
        if mix > 0 && fadeTimer == nil { apply() }
    }

    private func apply() {
        guard live else { return }
        if mix <= 0 {
            gamma.restore()
            return
        }
        gamma.apply(strength: effectiveStrength, brightness: effectiveBrightness)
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
