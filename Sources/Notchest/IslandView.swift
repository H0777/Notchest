import SwiftUI
import UniformTypeIdentifiers

var notchestAccent: Color { NotchestPalette.accent(UserDefaults.standard.string(forKey: "accentTheme")) }
private let notchestMuted = NotchestPalette.secondary
private let notchestCard = Color.white.opacity(0.055)

private struct IslandTabBounds: PreferenceKey {
    static let defaultValue: [NotchestTab: Anchor<CGRect>] = [:]

    static func reduce(value: inout [NotchestTab: Anchor<CGRect>], nextValue: () -> [NotchestTab: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct IslandView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var developer: DeveloperModel
    @ObservedObject private var activities: ActivityCenter
    @ObservedObject private var planner: PlannerModel
    @ObservedObject private var project: ProjectMonitor
    let onPointerMove: () -> Void
    let activate: () -> Void
    private var search: String { model.clipboardSearch }
    private var targeted: Bool { model.dropTargeted }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    private var motionAllowed: Bool { !reduceMotion && model.islandPreferences.motionEnabled }
    private var navigationAnimation: Animation? {
        model.islandPreferences.motion.pageAnimation(enabled: motionAllowed)
    }
    private var tabDirection: CGFloat {
        guard !model.showingSetup, !model.paletteVisible else { return 0 }
        return IslandMotion.direction(from: model.previousTab, to: model.tab,
                                      in: NotchestTab.allCases.filter { $0 != .settings }, rtl: model.arabic)
    }
    private var contentIdentity: String { model.showingSetup ? "setup" : model.paletteVisible ? "palette" : model.tab.rawValue }

    init(model: AppModel, onPointerMove: @escaping () -> Void, activate: @escaping () -> Void) {
        self.model = model
        self.developer = model.developer
        self.activities = model.activity
        self.planner = model.planner
        self.project = model.project
        self.onPointerMove = onPointerMove
        self.activate = activate
    }

    var body: some View {
        let compact = model.display.size(preferences: model.islandPreferences, expanded: false)
        let expanded = model.display.size(preferences: model.islandPreferences, expanded: true)
        let corners = IslandCornerGeometry(compactHeight: compact.height, expandedHeight: expanded.height)
        return GeometryReader { geometry in
            let progress = corners.progress(at: geometry.size.height)
            let visibility = motionAllowed ? corners.contentVisibility(at: geometry.size.height) : (model.expanded ? 1 : 0)
            let showingContent = model.expanded || visibility > 0
            Color.clear
                .overlay(alignment: .top) {
                    // Lay out the page at its destination size. The moving window reveals it
                    // without rewrapping labels or rebuilding grids at every intermediate width.
                    ZStack {
                        if showingContent { expandedPage }
                    }
                    .frame(width: expanded.width, height: max(0, expanded.height - compact.height))
                    .opacity(visibility)
                    .offset(y: compact.height - 7 * (1 - visibility))
                    .allowsHitTesting(model.expanded && visibility > 0.45)
                    .accessibilityHidden(!model.expanded || visibility <= 0.45)
                }
                .overlay(alignment: .top) {
                    Button {
                        model.expanded.toggle()
                        if model.expanded { activate() }
                    } label: {
                        compactHeader
                            .padding(.horizontal, 17 + 12 * progress)
                            .frame(height: compact.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchestPressStyle())
                    .accessibilityLabel(model.expanded ? model.text("طيّ Notchest", "Collapse Notchest") : model.text("فتح Notchest", "Open Notchest"))
                    .help(model.text("انقر لفتح Notchest أو طيّها", "Click to open or collapse Notchest"))
                }
                .background {
                    NotchestIslandSurface(expansion: progress, opacity: model.workspace.validated().backgroundOpacity)
                }
                .overlay {
                    if targeted {
                        IslandShape(radius: corners.radius(at: geometry.size.height))
                            .strokeBorder(notchestAccent.opacity(0.65), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
        }
        .contentShape(Rectangle())
        .preferredColorScheme(.dark)
        .tint(notchestAccent)
        .environment(\.notchestMotionEnabled, model.islandPreferences.motionEnabled)
        // Movement inside the window can cross the curved outline without a window exit.
        .onContinuousHover { _ in onPointerMove() }
        .onTapGesture { if model.expanded { activate() } }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $model.dropTargeted, perform: receiveDrop)
        .onChange(of: targeted) { active in
            if active { model.select(.shelf) }
        }
    }

    private var expandedPage: some View {
        VStack(spacing: 14) {
            header
            tabs
            ZStack(alignment: .top) {
                content
                    .id(contentIdentity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(model.islandPreferences.motion.pageTransition(enabled: motionAllowed, direction: tabDirection))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            .animation(navigationAnimation, value: contentIdentity)
            footer
        }
        .padding(.horizontal, 32)
        .padding(.top, 10)
        .padding(.bottom, 15)
        .environment(\.layoutDirection, model.arabic ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: model.arabic ? "ar" : "en_US"))
    }

    private var compactHeader: some View {
        HStack(spacing: 8) {
            if model.clock.isRunning {
                Image(systemName: "timer").font(.system(size: 13, weight: .medium)).foregroundStyle(notchestAccent)
            } else {
                NotchestMark(monochrome: true).frame(width: 19, height: 19)
            }
            Spacer(minLength: model.display.notchWidth)
            if let activity = model.activityFlash {
                HStack(spacing: 3) {
                    Image(systemName: activity.kind == "download" ? "arrow.down.circle.fill" : activity.kind == "volume" ? "externaldrive.fill" : "bell.badge.fill")
                    Text(String(activity.title.prefix(8))).lineLimit(1)
                }.font(.system(size: 9, weight: .medium)).foregroundStyle(notchestAccent)
            } else if model.clock.isRunning {
                Text(model.timeLabel).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(notchestAccent)
            } else if model.stopwatchStarted != nil {
                Text(model.stopwatchLabel).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(notchestAccent)
            } else if let task = activities.activities.first(where: { $0.kind == "agent" && ["waiting", "running"].contains($0.state) && model.now.timeIntervalSince($0.updated) < 1800 }) {
                Label(model.text(task.state == "waiting" ? "تدخّلك" : "يعمل", task.state == "waiting" ? "Action" : "Working"), systemImage: task.state == "waiting" ? "hand.raised.fill" : "ellipsis")
                    .font(.system(size: 9, weight: .medium)).foregroundStyle(task.state == "waiting" ? NotchestPalette.amber : notchestAccent).help(task.title)
            } else if let window = developer.compactUsageWindow(at: Date()) {
                Text("\(Int(100 - window.usedPercent))% AI").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(notchestAccent)
            } else if model.awake {
                Image(systemName: "cup.and.saucer.fill").font(.system(size: 12)).foregroundStyle(notchestAccent)
            } else {
                Image(systemName: model.charging ? "battery.100percent.bolt" : "battery.75percent")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .environment(\.layoutDirection, .leftToRight)
    }

    private var header: some View {
        HStack(spacing: 10) {
            NotchestMark().frame(width: 25, height: 25)
                .frame(width: 35, height: 35)
                .background { NotchestPalette.iconSurface(notchestAccent) }
            Text("Notchest")
                .font(.system(size: 17, weight: .semibold)).tracking(-0.25)
            Spacer()
            if let battery = model.battery {
                HStack(spacing: 5) {
                    Image(systemName: model.charging ? "battery.100percent.bolt" : "battery.75percent")
                    Text("\(battery)%").monospacedDigit()
                }.font(.system(size: 11)).foregroundStyle(notchestMuted)
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.trailing, 6)
            }
            iconButton(model.pinned ? "pin.fill" : "pin", label: model.pinned ? model.text("إلغاء تثبيت اللوحة", "Unpin island") : model.text("تثبيت اللوحة", "Pin island"), selected: model.pinned) {
                model.pinned.toggle()
            }
            iconButton("magnifyingglass", label: model.text("لوحة الأوامر", "Command palette"), selected: model.paletteVisible) { model.paletteVisible.toggle(); activate() }
            iconButton("slider.horizontal.3", label: model.text("الإعدادات", "Settings"), selected: model.tab == .settings) { model.select(.settings) }
        }
    }

    private var tabs: some View {
        HStack(spacing: 3) {
            ForEach(NotchestTab.allCases.filter { $0 != .settings }) { tab in
                Button { model.select(tab) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(model.tab == tab ? NotchestPalette.tabColor(tab) : notchestMuted)
                        Text(tab.title(model.arabic)).font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, minHeight: 33)
                    .foregroundStyle(model.tab == tab || contrast == .increased ? .white : notchestMuted)
                    .contentShape(Rectangle())
                }.buttonStyle(NotchestPressStyle()).accessibilityLabel(tab.title(model.arabic))
                    .accessibilityAddTraits(model.tab == tab ? .isSelected : [])
                    .anchorPreference(key: IslandTabBounds.self, value: .bounds) { [tab: $0] }
            }
        }
            .backgroundPreferenceValue(IslandTabBounds.self) { anchors in
                GeometryReader { proxy in
                    let selected = anchors[model.tab]
                    if let anchor = selected ?? anchors[.home] {
                        let frame = proxy[anchor]
                        RoundedRectangle(cornerRadius: 10)
                            .fill(.white.opacity(contrast == .increased ? 0.23 : 0.12))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(contrast == .increased ? 0.55 : 0.18), lineWidth: 0.75))
                            .frame(width: frame.width, height: frame.height)
                            // Absolute positioning mirrors in RTL, while the anchor resolves to physical coordinates.
                            .position(x: model.arabic ? proxy.size.width - frame.midX : frame.midX, y: frame.midY)
                            .opacity(selected == nil ? 0 : 1)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .padding(4).notchestPanel(cornerRadius: 15)
            .animation(navigationAnimation, value: model.tab)
    }

    @ViewBuilder private var content: some View {
        if model.showingSetup { SetupView(app: model) }
        else if model.paletteVisible { CommandPalette(app: model) }
        else {
        switch model.tab {
        case .home: ScrollView { home }
        case .developer: DeveloperView(app: model)
        case .tools: ToolsView(app: model)
        case .focus: focus
        case .clipboard: clipboard
        case .shelf: shelf
        case .notes: notes
        case .planner: PlannerView(app: model)
        case .settings: IslandSettingsView(model: model)
        }
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.now, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.system(size: 24, weight: .semibold)).tracking(-0.4)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                Text(model.now, format: .dateTime.hour().minute())
                    .font(.system(size: 20, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(notchestMuted)
                    .fixedSize()
            }.padding(.top, 3)
            let cards = model.workspace.validated().cards
            if let first = cards.first { homeCard(first, featured: true) }
            let width = model.display.size(preferences: model.islandPreferences, expanded: true).width
            let columns = min(max(1, cards.count - 1), width >= 1000 ? 4 : width >= 730 ? 3 : 2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
                ForEach(cards.dropFirst()) { card in homeCard(card, featured: false) }
            }
        }
    }

    @ViewBuilder private func homeCard(_ card: HomeCard, featured: Bool) -> some View {
        switch card {
        case .usage where featured:
            featuredUsage
        case .planner where featured:
            featuredPlanner
        case .usage:
            let remaining = developer.compactUsageWindow(at: Date()).map { "\(Int(100 - $0.usedPercent))%" }
            dashboardCard(icon: "chart.bar.xaxis", title: model.text("استهلاك الذكاء الاصطناعي", "AI usage"),
                          value: remaining.map { model.text("المتبقي في Codex · \($0)", "Codex · \($0) remaining") } ?? "Codex · Claude Code",
                          color: NotchestPalette.cyan) { model.tab = .developer; developer.section = .usage }
        case .activity:
            dashboardCard(featured: featured, icon: "waveform.path", title: model.text("نشاط المشروع", "Project activity"),
                          value: project.runs.first?.name ?? developer.workingDirectory.lastPathComponent,
                          color: NotchestPalette.mint) { model.tab = .developer; developer.section = .activity }
        case .code: dashboardCard(featured: featured, icon: "chevron.left.forwardslash.chevron.right", title: model.text("أدوات المطوّر", "Developer tools"), value: model.text("الطرفية وGit وأدوات الكود", "Terminal, Git & code tools"), color: NotchestPalette.violet) { model.tab = .developer; developer.section = .text }
        case .focus: dashboardCard(featured: featured, icon: "timer", title: model.text("التركيز", "Focus"), value: model.clock.isRunning ? model.timeLabel : model.text("مؤقّت وساعة إيقاف", "Timer & stopwatch"), color: NotchestPalette.coral) { model.tab = .focus }
        case .clipboard: dashboardCard(featured: featured, icon: "doc.on.clipboard", title: model.text("الحافظة", "Clipboard"), value: model.clipboardEnabled ? model.text("\(model.clips.count) عناصر هذا التشغيل", "\(model.clips.count) items this launch") : model.text("السجلّ متوقّف", "History is off"), color: NotchestPalette.mint) { model.tab = .clipboard }
        case .shelf: dashboardCard(featured: featured, icon: "tray", title: model.text("رفّ الملفات", "File shelf"), value: model.text("\(model.shelf.count) عناصر محفوظة", "\(model.shelf.count) saved items"), color: NotchestPalette.amber) { model.tab = .shelf }
        case .notes: dashboardCard(featured: featured, icon: "square.and.pencil", title: model.text("الملاحظات", "Notes"), value: model.note.isEmpty ? model.text("لا توجد ملاحظات", "No notes yet") : String(model.note.prefix(40)), color: NotchestPalette.rose) { model.tab = .notes }
        case .awake: dashboardCard(featured: featured, icon: "cup.and.saucer", title: model.text("إبقاء الجهاز مستيقظًا", "Keep Mac awake"), value: model.awake ? model.text("مفعّل", "On") : model.text("تشغيل لمدة ساعة", "Enable for one hour"), color: NotchestPalette.rose, actionTitle: model.awake ? model.text("إيقاف", "Turn off") : model.text("تشغيل", "Turn on")) { model.toggleAwake() }
        case .planner:
            let count = planner.visibleTasks(in: .today, at: model.now).count
            dashboardCard(icon: "checklist", title: model.text("مهام اليوم", "Today's tasks"),
                          value: planner.storage.issue != nil ? model.text("راجع بيانات المهام", "Review saved tasks") : count == 0 ? model.text("أضف مهمة", "Add a task") : model.text("\(count) مهام مفتوحة", "\(count) open tasks"), color: NotchestPalette.mint) { model.select(.planner) }
        }
    }

    private var featuredUsage: some View {
        let window = developer.compactUsageWindow(at: Date())
        let source = developer.usesAccountLimits ? model.text("الحساب", "Account") : model.text("السجلّات المحلية", "Local logs")
        let label = developer.provider.rawValue + " · " + source
        let value: String
        if let window {
            let remaining = Int(100 - window.usedPercent)
            value = model.text("المتبقي ‎\(remaining)%", "\(remaining)% remaining")
        } else if !developer.usesAccountLimits && !developer.trackingEnabled {
            value = model.text("القراءة متوقفة", "Tracking paused")
        } else if developer.provider == .claude {
            value = developer.localReadFailed || developer.usage.partial || developer.usage.fileCount == 0
                ? model.text("القراءة غير مكتملة", "No complete reading")
                : model.text("رموز اليوم ‎\(developer.usage.today.total.formatted())", "\(developer.usage.today.total.formatted()) tokens today")
        } else {
            value = model.text("لا توجد نسبة حديثة", "No recent limit")
        }
        let detail = developer.lastUsageSuccess.map { date in
            let style = Date.FormatStyle(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
            let time = date.formatted(style.locale(Locale(identifier: model.arabic ? "ar" : "en")))
            return model.text("آخر قراءة ناجحة \(time)", "Last successful read \(time)")
        } ?? model.text("بانتظار أول قراءة كاملة", "No successful reading yet")
        return featuredCard(icon: "chart.bar.xaxis", title: label, value: value, detail: detail,
                            color: NotchestPalette.cyan, actionTitle: model.text("التفاصيل", "Details"),
                            fraction: window.map { 1 - $0.usedPercent / 100 }) {
            developer.section = .usage
            model.select(.developer)
        }
    }

    @ViewBuilder private var featuredPlanner: some View {
        let title = model.text("المهمة التالية", "Up next")
        if planner.storage.issue != nil {
            featuredCard(icon: "exclamationmark.triangle", title: title, value: model.text("راجع بيانات المهام", "Review saved tasks"),
                         color: NotchestPalette.amber, actionTitle: model.text("مراجعة", "Review")) { model.select(.planner) }
        } else if let task = planner.nextOpenTask {
            let date = task.dueDate.map { $0.formatted(.dateTime.weekday(.wide).month().day().locale(Locale(identifier: model.arabic ? "ar" : "en"))) }
            featuredCard(icon: "checklist", title: title, value: task.title, detail: date ?? model.text("بلا موعد", "No due date"),
                         color: NotchestPalette.mint, actionTitle: model.canStartTaskFocus
                            ? model.text("ابدأ التركيز", "Start focus") : model.text("عرض المؤقّت", "View timer")) {
                if model.canStartTaskFocus { model.startFocus(for: task) }
                else {
                    model.stopwatchMode = model.stopwatchStarted != nil
                    model.select(.focus)
                }
            }
        } else {
            featuredCard(icon: "checklist", title: title, value: model.text("لا توجد مهام مفتوحة", "No open tasks"),
                         color: NotchestPalette.mint, actionTitle: model.plannerDraft.editingID == nil
                            ? model.text("أضف مهمة", "Add a task") : model.text("تابع التحرير", "Continue editing")) {
                model.plannerScope = .inbox
                model.select(.planner)
            }
        }
    }

    private func featuredCard(icon: String, title: String, value: String, detail: String? = nil, color: Color,
                              actionTitle: String, fraction: Double? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(color.opacity(0.10))
                    Circle().strokeBorder(color.opacity(0.20), lineWidth: 3)
                    if let fraction {
                        Circle().inset(by: 1.5).trim(from: 0, to: fraction)
                            .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Image(systemName: icon).font(.system(size: 21, weight: .medium)).foregroundStyle(color)
                }.frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
                    Text(value).font(.system(size: 21, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                    if let detail {
                        Text(detail).font(.system(size: 11)).foregroundStyle(notchestMuted)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Text(actionTitle)
                    Image(systemName: "arrow.forward").accessibilityHidden(true)
                }
                .font(.system(size: 12, weight: .semibold)).fixedSize()
                .foregroundStyle(NotchestPalette.ink).padding(.vertical, 9).padding(.horizontal, 14)
                .background(color, in: Capsule())
            }
            .padding(.horizontal, 19).padding(.vertical, 14).frame(minHeight: 99)
            .background(LinearGradient(colors: [color.opacity(0.16), .clear], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .notchestPanel(cornerRadius: 20, tint: color).notchestHover(radius: 20)
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(NotchestPressStyle()).help(value)
    }

    @ViewBuilder private func dashboardCard(featured: Bool = false, icon: String, title: String, value: String, color: Color,
                                            actionTitle: String? = nil, action: @escaping () -> Void) -> some View {
        if featured {
            featuredCard(icon: icon, title: title, value: value, color: color,
                         actionTitle: actionTitle ?? model.text("فتح", "Open"), action: action)
        } else {
            smallCard(icon: icon, title: title, value: value, color: color, action: action)
        }
    }

    private func smallCard(icon: String, title: String, value: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(color)
                    .frame(width: 33, height: 33)
                    .background { NotchestPalette.iconSurface(color) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.85)
                    Text(value).font(.system(size: 11)).foregroundStyle(notchestMuted).lineLimit(2)
                        .minimumScaleFactor(0.9).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.53))
                    .accessibilityHidden(true)
            }.padding(.horizontal, 11).frame(height: 69).notchestPanel(cornerRadius: 15).notchestHover(radius: 15)
        }.buttonStyle(NotchestPressStyle()).help(title + " · " + value)
    }

    private var focus: some View {
        HStack(spacing: 28) {
            ZStack {
                Circle().stroke(notchestAccent.opacity(0.09), lineWidth: 6)
                Circle().trim(from: 0, to: max(0.01, model.focusProgress)).stroke(notchestAccent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(motionAllowed ? .easeOut(duration: 0.23) : nil, value: model.focusProgress)
                VStack(spacing: 9) {
                    Text(model.text("تنفّس. ثم ابدأ.", "Breathe. Then begin."))
                        .font(.system(size: 10)).foregroundStyle(notchestMuted)
                    Text(model.focusDisplayLabel).font(.system(size: model.stopwatchMode ? 31 : 46, weight: .light, design: .rounded)).monospacedDigit()
                        .environment(\.layoutDirection, .leftToRight)
                    HStack(spacing: 5) {
                        Circle().fill(model.focusIsRunning ? notchestAccent : notchestMuted).frame(width: 4, height: 4)
                        Text(model.focusIsRunning ? model.text("جارٍ التركيز", "IN THE FLOW") : model.text("على مهلِك", "AT YOUR PACE"))
                    }.font(.system(size: 9, weight: .medium)).foregroundStyle(notchestMuted)
                }
            }.frame(width: 205, height: 205)
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(currentFocusTask?.title ?? model.text("شيء واحد في كل مرة.", "One thing at a time."))
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .lineLimit(2)
                    Text(focusSubtitle)
                        .font(.system(size: 11)).foregroundStyle(notchestMuted)
                }
                Button(model.stopwatchMode ? model.text("العودة للمؤقّت", "Switch to countdown") : model.text("استخدام ساعة الإيقاف", "Switch to stopwatch")) { model.stopwatchMode.toggle() }
                    .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(notchestAccent.opacity(0.7))
                if !model.stopwatchMode {
                HStack(spacing: 6) {
                    ForEach([5, 25, 50], id: \.self) { minutes in
                        Button { model.resetTimer(minutes: minutes) } label: {
                            Text("\(minutes) \(model.text("د", "min"))").font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .foregroundStyle(Int(model.clock.duration / 60) == minutes ? notchestAccent : notchestMuted)
                                .background(Int(model.clock.duration / 60) == minutes ? notchestAccent.opacity(0.1) : notchestCard, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }
                }
                HStack(spacing: 9) {
                    accentButton(model.focusIsRunning ? model.text("إيقاف مؤقّت", "Pause session") : model.text("ابدأ الجلسة", "Start session"), icon: model.focusIsRunning ? "pause.fill" : "play.fill") { if model.stopwatchMode { model.toggleStopwatch() } else { model.toggleTimer() } }
                    iconButton("arrow.counterclockwise", label: model.text("إعادة ضبط المؤقّت", "Reset timer")) { if model.stopwatchMode { model.resetStopwatch() } else { model.resetTimer() } }
                }
                if let task = currentFocusTask, task.completedAt == nil {
                    Button(model.text("إكمال المهمة", "Complete task")) {
                        planner.setCompleted(true, id: task.id)
                    }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(notchestAccent)
                }
                Text(model.text("\(model.sessions) جلسات مكتملة", "\(model.sessions) sessions completed"))
                    .font(.system(size: 10)).foregroundStyle(notchestMuted)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: .infinity).padding(.horizontal, 8)
    }

    private var currentFocusTask: PlannerTask? {
        guard planner.storage.issue == nil, !model.stopwatchMode, let taskID = model.clock.taskID else { return nil }
        return planner.tasks.first(where: { $0.id == taskID })
    }

    private var focusSubtitle: String {
        guard let task = currentFocusTask else { return model.text("اختر وقتًا، ودع الباقي ينتظر.", "Pick a time. Let the rest wait.") }
        return task.completedAt == nil ? model.text("جلسة تركيز لهذه المهمة", "Focusing on this task")
            : model.text("اكتملت المهمة", "Task completed")
    }

    private var clipboard: some View {
        VStack(spacing: 11) {
            if !model.clipboardEnabled {
                emptyState(icon: "doc.on.clipboard", title: model.text("ما تنسخه، يبقى قريبًا.", "Good ideas deserve a second copy."), detail: model.text("سجلّ نصوص اختياري، محفوظ في الذاكرة حتى إغلاق التطبيق.\nنتجاهل المحتوى الذي تميّزه التطبيقات بأنه سرّي.", "An optional text history kept in memory until you quit.\nContent marked confidential by its app is skipped.")) {
                    accentButton(model.text("تفعيل سجلّ الحافظة", "Enable clipboard history"), icon: "checkmark") { model.clipboardEnabled = true }
                }
            } else {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(notchestMuted)
                    TextField(model.text("ابحث في المنسوخات…", "Search your clipboard…"), text: $model.clipboardSearch).textFieldStyle(.plain)
                    Button { model.clips.removeAll() } label: { Image(systemName: "trash").foregroundStyle(notchestMuted) }
                        .buttonStyle(.plain).help(model.text("مسح السجلّ", "Clear history"))
                }.font(.system(size: 12)).padding(11).notchestPanel(cornerRadius: 11)
                if model.clips.isEmpty {
                    emptyState(icon: "sparkles", title: model.text("جاهزة لأول نسخة.", "Ready for your first copy."), detail: model.text("انسخ نصًا في أي تطبيق وسيظهر هنا.", "Copy text in any app and it will appear here.")) { EmptyView() }
                } else {
                    let results = model.clips.filter { search.isEmpty || $0.text.localizedCaseInsensitiveContains(search) }
                    if results.isEmpty {
                        emptyState(icon: "magnifyingglass", title: model.text("لا توجد نتائج", "No matches"), detail: model.text("جرّب كلمات أخرى.", "Try another search.")) { EmptyView() }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(results) { clip in
                                    Button { model.copy(clip) } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "text.alignleft").foregroundStyle(notchestAccent.opacity(0.7))
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(clip.text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.9)).lineLimit(2).multilineTextAlignment(.leading)
                                                Text(clip.source).font(.system(size: 9)).foregroundStyle(notchestMuted)
                                            }
                                            Spacer()
                                            Image(systemName: "doc.on.doc").foregroundStyle(notchestMuted)
                                        }.padding(11).frame(maxWidth: .infinity, alignment: .leading).notchestPanel(cornerRadius: 11)
                                    }.buttonStyle(.plain).help(model.text("نسخ النص", "Copy text"))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var shelf: some View {
        VStack(spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.text("محطّة صغيرة لملفاتك.", "A small stop for your files."))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                    Text(model.text("اسحب ملفًا إلى Notchest، ثم اسحبه إلى أي مكان.", "Drop files onto Notchest. Drag them out anywhere."))
                        .font(.system(size: 10)).foregroundStyle(notchestMuted)
                }
                Spacer()
                iconButton("plus", label: model.text("إضافة ملفات", "Add files")) { model.chooseFiles() }
            }
            if model.shelf.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 32, weight: .ultraLight)).foregroundStyle(notchestAccent.opacity(0.7))
                    Text(model.text("أفلت ملفاتك هنا", "Drop something here" )).font(.system(size: 13, weight: .medium))
                    Button(model.text("أو اختر ملفات", "or choose files")) { model.chooseFiles() }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(notchestMuted)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 18).strokeBorder(notchestAccent.opacity(0.19), style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 9) {
                        ForEach(model.shelf) { item in
                            VStack(spacing: 6) {
                                HStack {
                                    Spacer()
                                    Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: { Image(systemName: "folder").font(.system(size: 10)) }
                                        .buttonStyle(.plain).help(model.text("إظهار في Finder", "Reveal in Finder"))
                                    Button { NSSharingService(named: .sendViaAirDrop)?.perform(withItems: [item.url]) } label: { Image(systemName: "paperplane").font(.system(size: 10)) }
                                        .buttonStyle(.plain).help(model.text("إرسال عبر AirDrop", "Send via AirDrop"))
                                    Button { model.removeFile(item) } label: { Image(systemName: "xmark").font(.system(size: 9)) }
                                        .buttonStyle(.plain).help(model.text("إزالة من الرفّ", "Remove from shelf"))
                                }.foregroundStyle(notchestMuted)
                                Button { model.openFile(item) } label: {
                                    VStack(spacing: 6) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 37, height: 37)
                                        Text(item.url.lastPathComponent).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                                    }.frame(maxWidth: .infinity)
                                }.buttonStyle(.plain)
                            }.padding(10).notchestPanel(cornerRadius: 13)
                                .onDrag { NSItemProvider(object: item.url as NSURL) }
                        }
                    }
                }
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.text("قبل أن تطير الفكرة.", "Before the thought flies away."))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                    Text(model.text("مساحة لك. تُحفظ تلقائيًا على هذا الماك.", "A space for you. Saved automatically on this Mac."))
                        .font(.system(size: 10)).foregroundStyle(notchestMuted)
                }
                Spacer()
                Image(systemName: "checkmark.circle.fill").foregroundStyle(notchestAccent.opacity(0.7)).font(.system(size: 12))
            }
            ZStack(alignment: .topLeading) {
                if model.note.isEmpty {
                    Text(model.text("فكرة، مهمّة، أو بداية شيء جميل…", "An idea, a to-do, the start of something good…"))
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.23)).padding(.horizontal, 5).padding(.top, 8)
                        .allowsHitTesting(false)
                }
                PlainTextEditor(text: $model.note, arabic: model.arabic, label: model.text("ملاحظاتك", "Your notes"))
            }.padding(12).notchestPanel(cornerRadius: 15)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let toast = model.toast {
                Image(systemName: "info.circle").foregroundStyle(notchestAccent).accessibilityHidden(true)
                Text(toast).font(.system(size: 10, weight: .medium)).foregroundStyle(notchestMuted).lineLimit(1)
            }
            Spacer()
            Button { model.expanded = false } label: {
                HStack(spacing: 7) {
                    Text("⌃ ⌥ Space").font(.system(size: 10, design: .monospaced))
                        .environment(\.layoutDirection, .leftToRight)
                    Image(systemName: "chevron.up").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(notchestMuted)
                .padding(.horizontal, 8).frame(height: 24)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
            }
            .buttonStyle(NotchestPressStyle())
            .help(model.text("طيّ Notchest", "Collapse Notchest"))
            .accessibilityLabel(model.text("طيّ Notchest", "Collapse Notchest"))
        }.padding(.top, 8).overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.10)).frame(height: 1) }
    }

    private func emptyState<Actions: View>(icon: String, title: String, detail: String, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 28, weight: .light)).foregroundStyle(notchestAccent.opacity(0.8))
            Text(title).font(.system(size: 17, weight: .semibold, design: .rounded))
            Text(detail).font(.system(size: 11)).foregroundStyle(notchestMuted).multilineTextAlignment(.center).lineSpacing(4)
            actions().padding(.top, 3)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func iconButton(_ icon: String, label: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(selected ? notchestAccent : .white.opacity(0.8))
                .frame(width: 32, height: 32).notchestGlass(selected: selected, radius: 12)
        }.buttonStyle(NotchestPressStyle()).help(label).accessibilityLabel(label)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func accentButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 15).padding(.vertical, 9).foregroundStyle(NotchestPalette.ink)
                .background(notchestAccent, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(NotchestPressStyle())
    }

    private func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        let valid = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !valid.isEmpty else { return false }
        model.select(.shelf)
        for provider in valid {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { value, _ in
                let url: URL?
                if let data = value as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let value = value as? URL { url = value }
                else if let string = value as? String { url = URL(string: string) }
                else { url = nil }
                if let url { Task { @MainActor in model.addFiles([url]) } }
            }
        }
        return true
    }
}

struct IslandShape: InsettableShape {
    var radius: CGFloat
    var insetAmount: CGFloat = 0
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }
    func path(in rect: CGRect) -> Path {
        Path(IslandOutline.path(in: rect, radius: radius, inset: insetAmount))
    }

    func inset(by amount: CGFloat) -> IslandShape { var copy = self; copy.insetAmount += amount; return copy }
}
