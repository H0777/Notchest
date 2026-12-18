import AppKit
import Combine
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement

struct NotchestDisplayOption: Identifiable, Equatable {
    let id: String
    let name: String
}

enum NotchestTab: String, CaseIterable, Identifiable {
    case home, developer, tools, focus, clipboard, shelf, notes, planner, settings
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "square.grid.2x2"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        case .tools: return "sparkles"
        case .focus: return "timer"
        case .clipboard: return "doc.on.clipboard"
        case .shelf: return "tray"
        case .notes: return "square.and.pencil"
        case .planner: return "checklist"
        case .settings: return "slider.horizontal.3"
        }
    }
    func title(_ arabic: Bool) -> String {
        switch self {
        case .home: return arabic ? "الرئيسية" : "Overview"
        case .developer: return arabic ? "المطوّر" : "Developer"
        case .tools: return arabic ? "أدوات" : "Tools"
        case .focus: return arabic ? "التركيز" : "Focus"
        case .clipboard: return arabic ? "الحافظة" : "Clipboard"
        case .shelf: return arabic ? "الملفات" : "Shelf"
        case .notes: return arabic ? "ملاحظات" : "Notes"
        case .planner: return arabic ? "المهام" : "Tasks"
        case .settings: return arabic ? "الإعدادات" : "Settings"
        }
    }
}

struct Clip: Identifiable {
    let id = UUID()
    let text: String
    let source: String
    let date = Date()
}

struct ShelfItem: Identifiable, Codable {
    let id: UUID
    let bookmark: Data
    let fallbackPath: String

    init(url: URL) throws {
        id = UUID()
        bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        fallbackPath = url.path
    }

    var url: URL {
        var stale = false
        return (try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale))
            ?? URL(fileURLWithPath: fallbackPath)
    }
}

@MainActor
final class AppModel: ObservableObject {
    let developer: DeveloperModel
    let planner: PlannerModel
    let projectBookmarks: ProjectBookmarks
    let tools = NativeTools()
    let activity = ActivityCenter()
    let monitor = SystemMonitor()
    let weather = WeatherModel()
    let stocks = StocksModel()
    let setup = SetupModel()
    let updates = UpdateModel()
    let project = ProjectMonitor()
    @Published var showingSetup = false
    @Published var setupCompleted: Bool {
        didSet { defaults.set(setupCompleted, forKey: "setupCompleted.v1") }
    }
    @Published var workspace: WorkspacePreferences {
        didSet { if let data = try? JSONEncoder().encode(workspace.validated()) { defaults.set(data, forKey: "workspace") } }
    }
    let notifications = NotchestNotifications()
    @Published var activityFlash: NotchestActivity?
    @Published var display = IslandDisplay()
    @Published var availableDisplays: [NotchestDisplayOption] = []
    @Published var selectedDisplayID: String {
        didSet { defaults.set(selectedDisplayID, forKey: "selectedDisplayID") }
    }
    @Published var accentTheme: String {
        didSet { defaults.set(accentTheme, forKey: "accentTheme") }
    }
    @Published var launchAtLogin: Bool
    @Published var islandPreferences: IslandPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(islandPreferences.validated()) { defaults.set(data, forKey: "islandPreferences") }
        }
    }
    @Published var expanded = false {
        didSet {
            guard expanded != oldValue, servicesRunning else { return }
            if expanded { now = Date() }
            scheduleClock()
        }
    }
    @Published var pinned = false
    @Published var paletteVisible = false
    @Published var paletteQuery = ""
    @Published var plannerDraft = PlannerDraft()
    private(set) var previousScope: PlannerScope = .today
    @Published var plannerScope: PlannerScope = .today {
        didSet { if oldValue != plannerScope { previousScope = oldValue } }
    }
    @Published var plannerDictationActive = false
    @Published var bookmarkDraft = ProjectBookmarkDraft()
    @Published var stopwatchMode = false
    @Published var stopwatchStarted: Date? { didSet { scheduleClock() } }
    @Published var stopwatchElapsed: TimeInterval = 0
    private(set) var previousTab: NotchestTab = .home
    @Published var tab: NotchestTab = .home {
        didSet { if oldValue != tab { previousTab = oldValue } }
    }
    @Published var now = Date()
    @Published var clock: FocusClock { didSet { scheduleClock() } }
    @Published var clips: [Clip] = []
    @Published var clipboardSearch = ""
    @Published var dropTargeted = false
    @Published var shelf: [ShelfItem] = []
    @Published var battery: Int?
    @Published var charging = false
    @Published var awakeUntil: Date? { didSet { scheduleClock() } }
    @Published var toast: String?
    @Published var sessions: Int {
        didSet { defaults.set(sessions, forKey: "sessions") }
    }
    @Published var arabic: Bool {
        didSet {
            defaults.set(arabic, forKey: "arabic")
            applyLanguage()
        }
    }
    @Published var hoverEnabled: Bool {
        didSet { defaults.set(hoverEnabled, forKey: "hoverEnabled") }
    }
    @Published var clipboardEnabled: Bool {
        didSet {
            defaults.set(clipboardEnabled, forKey: "clipboardEnabled")
            configureClipboard()
        }
    }
    @Published var note: String {
        didSet { defaults.set(note, forKey: "note") }
    }

    private let defaults: UserDefaults
    private var ticker: Timer?
    private var servicesRunning = false
    private var nextBatteryRead = Date.distantPast
    private var wakeObserver: NSObjectProtocol?
    var onPointerCheck: (() -> Void)?
    var compactTracking = false {
        didSet { if compactTracking != oldValue { scheduleClock() } }
    }
    private var clipboardTimer: Timer?
    private var pasteboardChange = 0
    private var assertion: IOPMAssertionID = 0
    private var toastTask: Task<Void, Never>?
    private var activityFlashTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, startServices: Bool = true, developer: DeveloperModel? = nil) {
        self.defaults = defaults
        self.developer = developer ?? DeveloperModel(defaults: defaults)
        planner = PlannerModel(defaults: defaults)
        projectBookmarks = ProjectBookmarks(defaults: defaults)
        setupCompleted = defaults.bool(forKey: "setupCompleted.v1")
        workspace = (defaults.data(forKey: "workspace").flatMap { try? JSONDecoder().decode(WorkspacePreferences.self, from: $0) } ?? WorkspacePreferences()).validated()
        selectedDisplayID = defaults.string(forKey: "selectedDisplayID") ?? "auto"
        accentTheme = defaults.string(forKey: "accentTheme") ?? "aurora"
        launchAtLogin = SMAppService.mainApp.status == .enabled
        islandPreferences = (defaults.data(forKey: "islandPreferences").flatMap { try? JSONDecoder().decode(IslandPreferences.self, from: $0) } ?? IslandPreferences()).validated()
        defaults.register(defaults: ["arabic": false, "hoverEnabled": true])
        arabic = defaults.bool(forKey: "arabic")
        hoverEnabled = defaults.bool(forKey: "hoverEnabled")
        clipboardEnabled = defaults.bool(forKey: "clipboardEnabled")
        note = defaults.string(forKey: "note") ?? ""
        sessions = defaults.integer(forKey: "sessions")
        clock = defaults.data(forKey: "focusClock").flatMap { try? JSONDecoder().decode(FocusClock.self, from: $0) } ?? FocusClock()
        shelf = defaults.data(forKey: "shelf").flatMap { try? JSONDecoder().decode([ShelfItem].self, from: $0) } ?? []
        applyLanguage()
        if startServices {
            servicesRunning = true
            readBattery()
            nextBatteryRead = Date().addingTimeInterval(30)
            configureClipboard()
            scheduleClock()
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        }
    }

    func text(_ arabic: String, _ english: String) -> String { self.arabic ? arabic : english }

    /// One switch drives every layer: views read `text`, and the service
    /// models receive the flag so their emitted strings follow the same
    /// language choice instead of showing both.
    func applyLanguage() {
        developer.arabicUI = arabic
        tools.arabicUI = arabic
        monitor.arabicUI = arabic
        weather.arabicUI = arabic
        stocks.arabicUI = arabic
        notifications.arabicUI = arabic
    }

    // Construct on demand from an allowlist. Never include logs, paths, device
    // identifiers, clipboard contents, or developer tool output.
    func diagnosticSummary(reduceMotion: Bool) -> String {
        let version = updates.currentVersion
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let motion = !islandPreferences.motionEnabled || reduceMotion ? "off" : islandPreferences.motion.rawValue
        func state<T>(_ list: LocalCollection<T>) -> String {
            switch list.issue {
            case .changed: return "reload"
            case .unreadable: return "unreadable"
            case .saveFailed: return "save-failed"
            case nil: return "ok"
            }
        }
        let summary = AIProvider.allCases.map { provider -> String in
            guard let status = developer.localStatus[provider] else { return "\(provider.rawValue) —" }
            let result = status.showingPrevious ? "stale" : status.partial ? "partial" : status.failed ? "failed" : "ok"
            return "\(provider.rawValue) \(result)"
        }.joined(separator: " · ")
        return """
        Notchest \(version) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(arabic ? "ar" : "en")
        Motion \(motion) · Hover \(hoverEnabled) · Pin \(pinned) · Displays \(availableDisplays.count)
        Tasks \(state(planner.storage)) · Bookmarks \(state(projectBookmarks.storage))
        Local usage · \(summary)
        """
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval {
                showToast(text("اسمح بNotchest في إعدادات عناصر تسجيل الدخول", "Allow Notchest in Login Items settings"))
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            showToast(error.localizedDescription)
        }
    }
    var remaining: Int { Int(ceil(clock.remaining(at: now))) }
    var timeLabel: String { String(format: "%02d:%02d", remaining / 60, remaining % 60) }
    var progress: Double { 1 - min(1, clock.remaining(at: now) / max(1, clock.duration)) }
    var awake: Bool { awakeUntil != nil }
    var stopwatchSeconds: Int { Int(stopwatchElapsed + (stopwatchStarted.map { max(0, now.timeIntervalSince($0)) } ?? 0)) }
    var stopwatchLabel: String { String(format: "%02d:%02d:%02d", stopwatchSeconds / 3600, stopwatchSeconds / 60 % 60, stopwatchSeconds % 60) }
    var focusDisplayLabel: String { stopwatchMode ? stopwatchLabel : timeLabel }
    var focusIsRunning: Bool { stopwatchMode ? stopwatchStarted != nil : clock.isRunning }
    var focusProgress: Double { stopwatchMode ? Double(stopwatchSeconds % 60) / 60 : progress }

    func toggleStopwatch() {
        now = Date()
        if let started = stopwatchStarted { stopwatchElapsed += now.timeIntervalSince(started); stopwatchStarted = nil }
        else { stopwatchStarted = now }
    }
    func resetStopwatch() { stopwatchStarted = nil; stopwatchElapsed = 0 }

    func select(_ tab: NotchestTab) {
        showingSetup = false
        self.tab = tab
        paletteVisible = false
        expanded = true
    }

    func finishSetup() {
        setupCompleted = true
        showingSetup = false
        select(.home)
    }

    func toggleTimer() {
        now = Date()
        if clock.isRunning { clock.pause(at: now) } else { clock.start(at: now) }
        saveClock()
    }

    var canStartTaskFocus: Bool {
        !clock.isRunning && stopwatchStarted == nil &&
            (clock.pausedRemaining <= 0 || clock.pausedRemaining >= clock.duration)
    }

    func startFocus(for task: PlannerTask) {
        guard canStartTaskFocus else {
            showToast(text("أنهِ الجلسة الحالية قبل بدء جلسة أخرى.", "Finish your current session before starting another."))
            return
        }
        now = Date()
        stopwatchMode = false
        clock.reset(minutes: Int(clock.duration / 60))
        clock.taskID = task.id
        clock.start(at: now)
        saveClock()
        select(.focus)
    }

    func resetTimer(minutes: Int? = nil) {
        clock.reset(minutes: minutes ?? Int(clock.duration / 60))
        now = Date()
        saveClock()
    }

    // Pointer recovery and visible time are separate. Only publish a new
    // date when a displayed value can change, even while checking the mouse.
    var clockInterval: TimeInterval {
        if expanded || compactTracking || clock.isRunning || stopwatchStarted != nil || awake { return 1 }
        return 30
    }

    private func scheduleClock() {
        guard servicesRunning, ticker?.timeInterval != clockInterval else { return }
        ticker?.invalidate()
        let interval = clockInterval
        let timer = Timer(fire: Date().addingTimeInterval(interval), interval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval == 1 ? 0.05 : 1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func tick(at date: Date = Date()) {
        if expanded || compactTracking { onPointerCheck?() }
        let minuteChanged = floor(date.timeIntervalSinceReferenceDate / 60) != floor(now.timeIntervalSinceReferenceDate / 60)
        let playing = expanded && tab == .tools && tools.section == "media" && tools.musicPlaying
        let limitsVisible = expanded && tab == .developer && developer.section == .usage
        if clock.isRunning || stopwatchStarted != nil || playing || limitsVisible || minuteChanged {
            now = date
        }
        // Calling a mutating method on @Published would invalidate all views even on a no-op.
        if let deadline = clock.deadline, deadline <= date, clock.finishIfNeeded(at: date) {
            sessions += 1
            saveClock()
            NSSound(named: "Glass")?.play()
            showToast(text("اكتملت جلستك. وقت الاستراحة!", "Session complete. Take a breath."))
            notifications.post(notifications.focusCompleteText, notifications.focusBodyText)
            tab = .focus
            expanded = true
        }
        if let awakeUntil, awakeUntil <= date { stopAwake() }
        if date >= nextBatteryRead || nextBatteryRead.timeIntervalSince(date) > 31 {
            nextBatteryRead = date.addingTimeInterval(30)
            readBattery()
        }
    }

    private func saveClock() {
        if let data = try? JSONEncoder().encode(clock) { defaults.set(data, forKey: "focusClock") }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func flashActivity(_ item: NotchestActivity) {
        activityFlashTask?.cancel()
        activityFlash = item
        activityFlashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.activityFlash = nil
        }
    }

    private func configureClipboard() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        if !clipboardEnabled { clips.removeAll(); return }
        pasteboardChange = NSPasteboard.general.changeCount
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollClipboard() }
        }
        if let clipboardTimer { RunLoop.main.add(clipboardTimer, forMode: .common) }
    }

    static func mayRecordClipboard(types: [String]) -> Bool {
        let excluded: Set<String> = [
            "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType",
            "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword",
            "de.petermaurer.TransientPasteboardType", "com.typeit4me.clipping"
        ]
        return excluded.isDisjoint(with: types)
    }

    private func pollClipboard() {
        let pb = NSPasteboard.general
        guard clipboardEnabled, pb.changeCount != pasteboardChange else { return }
        pasteboardChange = pb.changeCount
        guard Self.mayRecordClipboard(types: (pb.types ?? []).map(\.rawValue)),
              let value = pb.string(forType: .string), !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              value.utf8.count <= 32_768 else { return }
        clips.removeAll { $0.text == value }
        clips.insert(Clip(text: value, source: NSWorkspace.shared.frontmostApplication?.localizedName ?? ""), at: 0)
        clips = Array(clips.prefix(30))
    }

    func copy(_ clip: Clip) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let copied = pb.setString(clip.text, forType: .string)
        pasteboardChange = pb.changeCount
        showToast(copied ? text("تم النسخ", "Copied to clipboard") : text("تعذّر النسخ. حاول مجددًا.", "Copy failed. Try again."))
    }

    func chooseFiles() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = text("إضافة إلى الرف", "Add to Shelf")
        if panel.runModal() == .OK { addFiles(panel.urls) }
    }

    func addFiles(_ urls: [URL]) {
        var failures = 0
        for url in urls where url.isFileURL {
            guard !shelf.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { continue }
            guard shelf.count < 24 else { showToast(text("الرف يتّسع لـ 24 ملفًا", "The shelf holds up to 24 items")); break }
            do { shelf.append(try ShelfItem(url: url)) } catch { failures += 1 }
        }
        saveShelf()
        if failures > 0 { showToast(text("تعذّرت إضافة بعض الملفات", "Some files could not be added")) }
    }

    func removeFile(_ item: ShelfItem) {
        shelf.removeAll { $0.id == item.id }
        saveShelf()
    }

    private func saveShelf() {
        if let data = try? JSONEncoder().encode(shelf) { defaults.set(data, forKey: "shelf") }
    }

    func openFile(_ item: ShelfItem) {
        if !NSWorkspace.shared.open(item.url) {
            showToast(text("الملف غير متاح. قد يكون نُقل أو حُذف.", "File unavailable. It may have moved or been removed."))
        }
    }

    func toggleAwake() {
        if awake { stopAwake(); return }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn), "Notchest focus session" as CFString, &assertion)
        if result == kIOReturnSuccess { awakeUntil = Date().addingTimeInterval(3600) }
        else { showToast(text("تعذّر تفعيل إبقاء الجهاز مستيقظًا", "Could not keep the Mac awake")) }
    }

    private func stopAwake() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        awakeUntil = nil
    }

    private func readBattery() {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let capacity = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let percent = min(100, max(0, capacity * 100 / maximum))
            let pluggedIn = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if battery != percent { battery = percent }
            if charging != pluggedIn { charging = pluggedIn }
            return
        }
        if battery != nil { battery = nil }
        if !charging { charging = true }
    }

    func shutdown() {
        servicesRunning = false
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        onPointerCheck = nil
        ticker?.invalidate()
        ticker = nil
        clipboardTimer?.invalidate()
        toastTask?.cancel()
        activityFlashTask?.cancel()
        saveClock()
        stopAwake()
    }
}
