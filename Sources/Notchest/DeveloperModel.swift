import AppKit
import Combine
import CryptoKit

enum DeveloperSection: String, CaseIterable, Identifiable {
    case usage, text, terminal, command, git, activity, snippets
    var id: String { rawValue }
    func title(_ ar: Bool) -> String {
        switch self {
        case .usage: return ar ? "استهلاك AI" : "AI usage"
        case .text: return ar ? "أدوات الكود" : "Code tools"
        case .terminal: return ar ? "الطرفية" : "Terminal"
        case .command: return ar ? "الأوامر" : "Commands"
        case .git: return "Git"
        case .activity: return ar ? "النشاط" : "Activity"
        case .snippets: return ar ? "المقتطفات" : "Snippets"
        }
    }
}

struct Snippet: Codable, Identifiable {
    var id = UUID()
    var name: String
    var text: String
}

struct GitHubPull: Decodable, Identifiable {
    let number: Int
    let title: String
    let url: URL
    let isDraft: Bool
    let headRefName: String
    var id: Int { number }
}

enum RepositoryResult {
    case status(String)
    case pulls([GitHubPull])
    case failure(ServiceText)
}

struct LocalUsageStatus {
    let attemptedAt: Date
    let succeededAt: Date?
    let failed: Bool
    let partial: Bool
    let showingPrevious: Bool
}

struct UsageRefreshSchedule {
    static let localInterval: TimeInterval = 5
    static let liveInterval: TimeInterval = 60
    private(set) var failures = 0
    private(set) var nextAttempt = Date.distantPast

    mutating func succeeded(at date: Date) {
        failures = 0
        nextAttempt = date.addingTimeInterval(Self.liveInterval)
    }

    mutating func failed(at date: Date) {
        failures = min(failures + 1, 5)
        nextAttempt = date.addingTimeInterval(min(300, 30 * pow(2, Double(failures - 1))))
    }
}

@MainActor
final class DeveloperModel: ObservableObject {
    var onCommandFinished: ((Int32) -> Void)?
    var onUsageAlert: ((UsageLimitAlert) -> Void)?
    private(set) var previousSection: DeveloperSection = .usage
    @Published var section: DeveloperSection = .usage {
        didSet { if oldValue != section { previousSection = oldValue } }
    }
    @Published var provider: AIProvider = .codex
    @Published var usage = UsageSnapshot() { didSet { scheduleLimitExpiry() } }
    @Published private(set) var usageByProvider: [AIProvider: UsageSnapshot] = [:]
    @Published var usageAlertsEnabled: Bool {
        didSet { defaults.set(usageAlertsEnabled, forKey: "usageAlertsEnabled") }
    }
    private var alertPolicy = UsageAlertPolicy()
    @Published var refreshing = false
    @Published var liveCodex: CodexLiveSnapshot? { didSet { scheduleLimitExpiry() } }
    @Published var liveCodexLoading = false
    @Published private var liveError: ServiceText?
    var liveCodexError: String? { liveError?.resolved(arabicUI: arabicUI) }
    @Published private(set) var localStatus: [AIProvider: LocalUsageStatus] = [:]
    var localReadFailed: Bool { localStatus[provider]?.failed == true }
    @Published var liveAutoRefreshEnabled: Bool {
        didSet {
            defaults.set(liveAutoRefreshEnabled, forKey: "aiLiveAutoRefresh")
            configureRefreshTimer()
            scheduleLimitExpiry()
            if liveAutoRefreshEnabled { refreshLiveCodex() } else { cancelLiveRefresh() }
        }
    }
    @Published var trackingEnabled: Bool {
        didSet {
            defaults.set(trackingEnabled, forKey: "aiTracking")
            configureRefreshTimer()
            if trackingEnabled { refreshUsage() }
            else {
                cancelUsageRefresh()
                usage = UsageSnapshot()
                usageByProvider = [:]
                localStatus = [:]
                Task.detached(priority: .utility) { UsageReader.clearCache() }
            }
        }
    }
    @Published var workbenchInput = "" { didSet { cancelTransform() } }
    @Published var workbenchOutput = "" { didSet { cancelTransform() } }
    @Published private(set) var transforming = false
    private(set) var outputRevision = UUID()
    private let transformer = TextTransformer()
    private var transformTask: Task<Void, Never>?
    @Published var workbenchError = false
    @Published var command = ""
    @Published var commandOutput = ""
    @Published var commandRunning = false
    @Published var commandExit: Int32?
    @Published var workingDirectory = FileManager.default.homeDirectoryForCurrentUser {
        didSet {
            guard workingDirectory != oldValue else { return }
            defaults.set(workingDirectory.path, forKey: "workingDirectory")
            cancelRepositoryRead()
            gitOutput = ""
            pulls = []
            pullFailure = nil
            gitFailure = nil
        }
    }
    @Published var gitOutput = ""
    @Published var gitBusy = false
    @Published var showingPulls = false {
        didSet { if showingPulls != oldValue { cancelRepositoryRead() } }
    }
    @Published var pulls: [GitHubPull] = []
    @Published private var pullFailure: ServiceText?
    @Published private var gitFailure: ServiceText?
    var pullError: String? { pullFailure?.resolved(arabicUI: arabicUI) }
    var gitError: String? { gitFailure?.resolved(arabicUI: arabicUI) }
    private var repositoryTask: Task<Void, Never>?
    private var repositoryGeneration = UUID()
    @Published var regexPattern = "" { didSet { cancelTransform() } }
    @Published var snippets: [Snippet] = []
    /// Set from the app's language choice; developer-tool wording resolves through it.
    var arabicUI = true
    private var process: Process?
    private var outputPipe: Pipe?
    private var timer: Timer?
    private var started = false
    private var expiryTimer: Timer?
    var hasRefreshTimer: Bool { timer != nil }
    private var usageTask: Task<Void, Never>?
    private var usageGeneration = UUID()
    private var liveTask: Task<Void, Never>?
    private var liveGeneration = UUID()
    private var liveSchedule = UsageRefreshSchedule()
    private var wakeObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private let defaults: UserDefaults
    private let scanUsage: @Sendable (AIProvider, URL) -> UsageSnapshot
    private let fetchLive: @Sendable () throws -> CodexLiveSnapshot

    init(defaults: UserDefaults = .standard,
         scanUsage: @escaping @Sendable (AIProvider, URL) -> UsageSnapshot = { UsageReader.scan(provider: $0, directory: $1) },
         fetchLive: @escaping @Sendable () throws -> CodexLiveSnapshot = { try CodexLiveReader.fetch() }) {
        self.defaults = defaults
        self.scanUsage = scanUsage
        self.fetchLive = fetchLive
        usageAlertsEnabled = defaults.bool(forKey: "usageAlertsEnabled")
        trackingEnabled = defaults.object(forKey: "aiTracking") == nil || defaults.bool(forKey: "aiTracking")
        liveAutoRefreshEnabled = defaults.bool(forKey: "aiLiveAutoRefresh")
        workingDirectory = defaults.string(forKey: "workingDirectory").map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser
        snippets = defaults.data(forKey: "snippets").flatMap { try? JSONDecoder().decode([Snippet].self, from: $0) } ?? []
    }

    var usageDirectory: URL {
        directory(for: provider)
    }
    func directory(for provider: AIProvider) -> URL {
        if let path = defaults.string(forKey: "usageDirectory.\(provider.rawValue)") { return URL(fileURLWithPath: path) }
        return provider.defaultDirectory
    }

    var usesAccountLimits: Bool { provider == .codex && liveAutoRefreshEnabled }

    var lastUsageSuccess: Date? {
        usesAccountLimits ? liveCodex?.fetchedAt : localStatus[provider]?.succeededAt
    }

    func compactUsageWindow(at date: Date) -> UsageWindow? {
        guard provider == .codex else { return nil }
        let window: UsageWindow?
        if liveAutoRefreshEnabled {
            guard liveCodexError == nil, let liveCodex, date.timeIntervalSince(liveCodex.fetchedAt) < 120 else { return nil }
            window = liveCodex.primary
        } else {
            guard trackingEnabled, !localReadFailed, !usage.partial, let observed = usage.observedAt, date.timeIntervalSince(observed) < 120 else { return nil }
            window = usage.primary
        }
        guard let window, (0...100).contains(window.usedPercent), (window.resetsAt ?? .distantFuture) > date else { return nil }
        return window
    }

    // Invalidate the compact percentage at the exact freshness boundary, even
    // when the island's idle clock only wakes twice per minute.
    private func scheduleLimitExpiry() {
        expiryTimer?.invalidate()
        expiryTimer = nil
        guard started, provider == .codex else { return }
        let observed = liveAutoRefreshEnabled ? liveCodex?.fetchedAt : usage.observedAt
        let primary = liveAutoRefreshEnabled ? liveCodex?.primary : usage.primary
        guard let observed, let primary else { return }
        let expiry = min(observed.addingTimeInterval(120), primary.resetsAt ?? .distantFuture)
        guard expiry > Date() else { return }
        let timer = Timer(fire: expiry, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send() }
        }
        expiryTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func configureRefreshTimer() {
        guard started else { return }
        timer?.invalidate()
        timer = nil
        guard trackingEnabled || liveAutoRefreshEnabled else { return }
        let interval = trackingEnabled ? UsageRefreshSchedule.localInterval : UsageRefreshSchedule.liveInterval
        let fire = trackingEnabled || liveCodexLoading ? Date().addingTimeInterval(interval) : max(Date(), liveSchedule.nextAttempt)
        let timer = Timer(fire: fire, interval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAutomatically() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func start() {
        guard !started else { return }
        started = true
        refreshAutomatically()
        configureRefreshTimer()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.timer != nil else { return }
                self.resumeUsageUpdates()
            }
        }
        activeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.timer != nil else { return }
                self.refreshAutomatically()
            }
        }
    }

    func stop() {
        started = false
        expiryTimer?.invalidate()
        expiryTimer = nil
        timer?.invalidate()
        timer = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        wakeObserver = nil; activeObserver = nil
        cancelUsageRefresh()
        cancelLiveRefresh()
        cancelCommand()
        cancelTransform()
        cancelRepositoryRead()
    }

    func refreshAutomatically(at date: Date = Date()) {
        refreshUsage()
        if liveAutoRefreshEnabled, date >= liveSchedule.nextAttempt { refreshLiveCodex() }
    }

    func resumeUsageUpdates() {
        // A request begun before sleep may have a dead pipe or stale filesystem view.
        cancelUsageRefresh()
        cancelLiveRefresh()
        scheduleLimitExpiry()
        refreshAutomatically()
    }

    func refreshAllUsage() {
        refreshUsage()
        if liveAutoRefreshEnabled { refreshLiveCodex() }
    }

    private func cancelUsageRefresh() {
        usageGeneration = UUID()
        usageTask?.cancel(); usageTask = nil
        refreshing = false
    }

    private func cancelLiveRefresh() {
        liveGeneration = UUID()
        liveTask?.cancel(); liveTask = nil
        liveCodexLoading = false
    }

    func refreshUsage() {
        guard trackingEnabled, !refreshing else { return }
        refreshing = true
        let generation = UUID()
        usageGeneration = generation
        let provider = provider
        let directory = usageDirectory
        let directories = Dictionary(uniqueKeysWithValues: AIProvider.allCases.map { ($0, self.directory(for: $0)) })
        let scan = scanUsage
        usageTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) {
                var result: [AIProvider: UsageSnapshot] = [:]
                for item in AIProvider.allCases {
                    guard !Task.isCancelled else { break }
                    result[item] = scan(item, directories[item]!)
                }
                return result
            }
            let snapshots = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard let self else { return }
            guard self.usageGeneration == generation else { return }
            defer { self.refreshing = false }
            guard !Task.isCancelled, self.provider == provider, self.usageDirectory == directory, self.trackingEnabled else { return }
            for (item, snapshot) in snapshots {
                let failed = snapshot.missingDirectory || snapshot.unreadableFiles > 0 || (snapshot.partial && snapshot.fileCount == 0)
                let attempt = snapshot.scannedAt ?? Date()
                let lastSuccess = self.localStatus[item]?.succeededAt
                self.localStatus[item] = LocalUsageStatus(attemptedAt: attempt,
                    succeededAt: failed || snapshot.partial ? lastSuccess : attempt,
                    failed: failed, partial: snapshot.partial || snapshot.unreadableFiles > 0,
                    showingPrevious: failed && snapshot.fileCount == 0 && (self.usageByProvider[item]?.fileCount ?? 0) > 0)
                if self.localStatus[item]?.showingPrevious == true { continue }
                self.usageByProvider[item] = snapshot
            }
            guard let snapshot = self.usageByProvider[provider] else { return }
            self.usage = snapshot
            if self.usageAlertsEnabled, !self.liveAutoRefreshEnabled, provider == .codex,
               !self.localReadFailed, !snapshot.partial, let observed = snapshot.observedAt,
               Date().timeIntervalSince(observed) < 120 {
                self.alertPolicy.evaluate([snapshot.primary, snapshot.secondary].compactMap { $0 }).forEach { self.onUsageAlert?($0) }
            }
        }
    }

    func changeProvider(_ provider: AIProvider) {
        guard provider != self.provider else { refreshAllUsage(); return }
        cancelUsageRefresh()
        self.provider = provider
        usage = usageByProvider[provider] ?? UsageSnapshot()
        refreshAutomatically()
    }

    func refreshLiveCodex() {
        guard !liveCodexLoading else { return }
        liveCodexLoading = true
        let generation = UUID()
        liveGeneration = generation
        let fetch = fetchLive
        liveTask = Task { [weak self] in
            let worker = Task.detached(priority: .utility) { Result { try fetch() } }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard let self, !Task.isCancelled, self.liveGeneration == generation else { return }
            self.liveCodexLoading = false
            defer {
                if self.started && !self.trackingEnabled && self.liveAutoRefreshEnabled {
                    self.timer?.fireDate = self.liveSchedule.nextAttempt
                }
            }
            switch result {
            case .success(let snapshot):
                self.liveCodex = snapshot; self.liveError = nil
                self.liveSchedule.succeeded(at: Date())
                if self.usageAlertsEnabled { self.alertPolicy.evaluate([snapshot.primary, snapshot.secondary].compactMap { $0 }).forEach { self.onUsageAlert?($0) } }
            case .failure(let error):
                self.liveError = (error as? CodexLiveError)?.text ?? CodexLiveError.failed.text
                self.liveSchedule.failed(at: Date())
            }
        }
    }

    func chooseUsageFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = usageDirectory
        if panel.runModal() == .OK, let url = panel.url {
            setUsageDirectory(url)
        }
    }

    func setUsageDirectory(_ url: URL) {
        cancelUsageRefresh()
        defaults.set(url.path, forKey: "usageDirectory.\(provider.rawValue)")
        usageByProvider[provider] = nil
        usage = UsageSnapshot(); localStatus[provider] = nil
        refreshUsage()
    }

    // Serialize transforms so repeated requests cannot parse several large documents at once.
    private actor TextTransformer {
        func run(_ operation: String, input: String, pattern: String, arabic: Bool) throws -> String {
            try Task.checkCancellation()
            return try autoreleasepool {
                try DeveloperModel.transform(operation, text: input, pattern: pattern, arabicUI: arabic)
            }
        }
    }

    func cancelTransform() {
        guard let task = transformTask else { return }
        task.cancel()
        transformTask = nil
        transforming = false
    }

    @discardableResult
    func transform(_ operation: String) -> Task<Void, Never> {
        cancelTransform()
        let input = workbenchInput, pattern = regexPattern, arabic = arabicUI
        transforming = true
        let task = Task { [weak self, transformer] in
            let result: String
            let failed: Bool
            do {
                result = try await transformer.run(operation, input: input, pattern: pattern, arabic: arabic)
                failed = false
            } catch {
                result = error.localizedDescription
                failed = true
            }
            guard let self, !Task.isCancelled else { return }
            self.transformTask = nil
            self.transforming = false
            self.workbenchError = failed
            self.outputRevision = UUID()
            self.workbenchOutput = result
        }
        transformTask = task
        return task
    }

    nonisolated static func transform(_ operation: String, text: String, pattern: String = "", arabicUI: Bool = true) throws -> String {
        func invalid(_ arabic: String, _ english: String) -> NSError { NSError(domain: "Notchest", code: 1, userInfo: [NSLocalizedDescriptionKey: ServiceText(arabic, english).resolved(arabicUI: arabicUI)]) }
        switch operation {
        case "JSON":
            let object = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
            try Task.checkCancellation()
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])
            return String(decoding: data, as: UTF8.self)
        case "Minify":
            let object = try JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
            try Task.checkCancellation()
            return String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed]), as: UTF8.self)
        case "Base64 ↑": return Data(text.utf8).base64EncodedString()
        case "Base64 ↓":
            guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)), let value = String(data: data, encoding: .utf8) else { throw invalid("ليست بيانات Base64 نصية صالحة", "Invalid Base64") }
            return value
        case "URL ↑": return text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? text
        case "URL ↓":
            guard let value = text.removingPercentEncoding else { throw invalid("ترميز رابط غير صالح", "Invalid URL encoding") }
            return value
        case "SHA-256": return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        case "UUID": return UUID().uuidString.lowercased()
        case "Epoch":
            if let seconds = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: seconds > 10_000_000_000 ? seconds / 1000 : seconds))
            }
            if let date = ISO8601DateFormatter().date(from: text.trimmingCharacters(in: .whitespacesAndNewlines)) { return String(Int(date.timeIntervalSince1970)) }
            throw invalid("أدخل وقت Unix أو تاريخ ISO 8601", "Use Unix seconds, milliseconds, or an ISO 8601 date")
        case "Regex":
            guard !pattern.isEmpty else { throw invalid("أدخل التعبير النمطي", "Enter a regular expression") }
            let expression = try NSRegularExpression(pattern: pattern)
            let source = text as NSString
            var count = 0, output = ""
            expression.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(location: 0, length: source.length)) { match, _, stop in
                if Task.isCancelled { stop.pointee = true; return }
                guard let match else { return }
                if count > 0 { output += "\n" }
                output += source.substring(with: match.range)
                count += 1
            }
            try Task.checkCancellation()
            return output + "\n\n" + ServiceText("عدد المطابقات: \(count)", "\(count) matches").resolved(arabicUI: arabicUI)
        case "Count": return ServiceText(
            "المحارف: \(text.count)\nالكلمات: \(text.split(whereSeparator: \.isWhitespace).count)\nبايتات UTF-8: \(text.utf8.count)\nالأسطر: \(text.components(separatedBy: .newlines).count)",
            "Characters: \(text.count)\nWords: \(text.split(whereSeparator: \.isWhitespace).count)\nUTF-8 bytes: \(text.utf8.count)\nLines: \(text.components(separatedBy: .newlines).count)"
        ).resolved(arabicUI: arabicUI)
        default: return text
        }
    }

    func chooseWorkingDirectory() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = workingDirectory
        if panel.runModal() == .OK, let url = panel.url { workingDirectory = url }
    }

    func runCommand() {
        guard !commandRunning, !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        commandRunning = true
        commandOutput = ""
        commandExit = nil
        let task = Process()
        let pipe = Pipe()
        let input = Pipe()
        let helper = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("NotchestCommand")
        if let helper, FileManager.default.isExecutableFile(atPath: helper.path) {
            task.executableURL = helper
            task.arguments = [command]
        } else {
            task.executableURL = URL(fileURLWithPath: "/bin/zsh")
            task.arguments = ["-c", command]
        }
        task.currentDirectoryURL = workingDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["TERM"] = "dumb"
        environment["NO_COLOR"] = "1"
        task.environment = environment
        task.standardOutput = pipe
        task.standardError = pipe
        task.standardInput = input
        outputPipe = pipe
        process = task
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            let string = String(decoding: data, as: UTF8.self)
            Task { @MainActor in
                guard let self, self.process === task else { return }
                self.commandOutput = String((self.commandOutput + string).suffix(120_000))
            }
        }
        task.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self, self.process === finished else { return }
                self.commandExit = finished.terminationStatus
                self.commandRunning = false
                self.onCommandFinished?(finished.terminationStatus)
            }
        }
        do { try task.run(); input.fileHandleForWriting.closeFile() }
        catch {
            commandOutput = error.localizedDescription
            commandRunning = false
            pipe.fileHandleForReading.readabilityHandler = nil
            process = nil
        }
    }

    func cancelCommand() {
        if let process, process.isRunning {
            // A command is a noninteractive zsh job. Interrupt its process group where possible.
            let pid = process.processIdentifier
            if getpgid(pid) == pid { kill(-pid, SIGINT) } else { process.interrupt() }
            Task { [weak self, weak process] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self, let process, self.process === process, process.isRunning else { return }
                if getpgid(pid) == pid { kill(-pid, SIGTERM) } else { process.terminate() }
            }
        }
    }

    private func cancelRepositoryRead() {
        repositoryGeneration = UUID()
        repositoryTask?.cancel()
        repositoryTask = nil
        gitBusy = false
    }

    func refreshGit() { readRepository { Self.fetchGit(directory: $0) } }
    func refreshPulls() { readRepository { Self.fetchPulls(directory: $0) } }

    @discardableResult
    func readRepository(_ read: @escaping @Sendable (URL) -> RepositoryResult) -> Task<Void, Never>? {
        guard !gitBusy else { return nil }
        gitBusy = true
        let directory = workingDirectory
        let generation = UUID()
        repositoryGeneration = generation
        let forPulls = showingPulls
        let task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let worker = Task.detached(priority: .utility) { read(directory) }
            let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard let self, !Task.isCancelled, self.repositoryGeneration == generation,
                  self.workingDirectory == directory else { return }
            self.gitBusy = false
            self.repositoryTask = nil
            switch result {
            case .status(let text): self.gitOutput = text; self.gitFailure = nil
            case .pulls(let items): self.pulls = items; self.pullFailure = nil
            case .failure(let message):
                if forPulls { self.pulls = []; self.pullFailure = message }
                else { self.gitOutput = ""; self.gitFailure = message }
            }
        }
        repositoryTask = task
        return task
    }

    nonisolated static func fetchGit(directory: URL) -> RepositoryResult {
        let commands = [(["status", "--short", "--branch"], "STATUS"), (["diff", "--stat"], "DIFF"),
                        (["log", "-5", "--oneline"], "RECENT COMMITS")]
        do {
            var sections = [String]()
            for (args, title) in commands {
                try Task.checkCancellation()
                let reply = try ToolProcess.read(URL(fileURLWithPath: "/usr/bin/git"), args, directory: directory)
                // An unborn branch has no history yet.
                if reply.status != 0 && args.first == "log" {
                    let head = try ToolProcess.read(URL(fileURLWithPath: "/usr/bin/git"),
                                                    ["rev-parse", "--verify", "--quiet", "HEAD"], directory: directory)
                    if head.status == 1 { continue }
                }
                guard reply.status == 0 else { throw CocoaError(.fileReadUnknown) }
                sections.append("\(title)\n" + String(decoding: reply.data.prefix(100_000), as: UTF8.self))
            }
            return .status(sections.joined(separator: "\n\n"))
        } catch {
            return .failure(ServiceText("تعذّرت قراءة Git. تحقّق من مجلّد المستودع ثم أعد المحاولة.",
                                        "Could not read Git. Check the repository folder and retry."))
        }
    }

    nonisolated static func githubExecutable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let paths = (environment["PATH"] ?? "").split(separator: ":").map { String($0) + "/gh" }
            + [homeDirectory.appendingPathComponent(".local/bin/gh").path,
               "/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
        return paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
            .map { URL(fileURLWithPath: $0) }
    }

    nonisolated static func fetchPulls(directory: URL) -> RepositoryResult {
        guard let executable = githubExecutable() else {
            return .failure(ServiceText("ثبّت GitHub CLI وسجّل الدخول إليه", "Install GitHub CLI (gh) and sign in"))
        }
        do {
            let args = ["pr", "list", "--limit", "30", "--json", "number,title,url,isDraft,headRefName"]
            let reply = try ToolProcess.read(executable, args, timeout: 20, directory: directory)
            guard reply.status == 0 else { throw CocoaError(.fileReadUnknown) }
            return .pulls(try parsePulls(reply.data))
        } catch {
            return .failure(ServiceText("تعذّرت قراءة طلبات السحب. تحقّق من المستودع والاتصال وتسجيل الدخول في gh.",
                                        "Could not read pull requests. Check the repository, connection and gh sign-in."))
        }
    }

    nonisolated static func parsePulls(_ data: Data) throws -> [GitHubPull] {
        try JSONDecoder().decode([GitHubPull].self, from: data).filter { $0.url.scheme?.lowercased() == "https" && $0.url.host != nil }
    }

    nonisolated static func capture(executable: String, arguments: [String]) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data.prefix(100_000), as: UTF8.self)
        } catch { return error.localizedDescription }
    }

    func addSnippet(arabic: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = arabic ? "مقتطف جديد" : "New snippet"
        alert.addButton(withTitle: arabic ? "حفظ" : "Save")
        alert.addButton(withTitle: arabic ? "إلغاء" : "Cancel")
        let name = NSTextField(frame: NSRect(x: 0, y: 95, width: 360, height: 24))
        name.placeholderString = arabic ? "اسم المقتطف" : "Snippet name"
        let text = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 85))
        text.placeholderString = arabic ? "النص أو الكود" : "Text or code"
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 120))
        container.addSubview(name); container.addSubview(text)
        alert.accessoryView = container
        alert.window.initialFirstResponder = name
        if alert.runModal() == .alertFirstButtonReturn, !name.stringValue.isEmpty, !text.stringValue.isEmpty {
            snippets.append(Snippet(name: name.stringValue, text: text.stringValue))
            saveSnippets()
        }
    }

    func deleteSnippet(_ snippet: Snippet) { snippets.removeAll { $0.id == snippet.id }; saveSnippets() }
    private func saveSnippets() { if let data = try? JSONEncoder().encode(snippets) { defaults.set(data, forKey: "snippets") } }
}
