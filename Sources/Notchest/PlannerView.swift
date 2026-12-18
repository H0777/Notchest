import SwiftUI

private typealias PlannerViewState<Value> = SwiftUI.State<Value>

struct PlannerView: View {
    @ObservedObject var app: AppModel
    @ObservedObject private var planner: PlannerModel
    @StateObject private var dictation = PlannerDictation()
    @PlannerViewState private var choosingDate = false
    @PlannerViewState private var pendingDelete: PlannerTask?
    @PlannerViewState private var exporting: Set<PlannerTask.ID> = []
    @FocusState private var titleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @Environment(\.notchestMotionEnabled) private var motionEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    private var animate: Bool { motionEnabled && !reduceMotion }
    private var scope: PlannerScope { app.plannerScope }
    private var dueDate: Date? { app.plannerDraft.dueDate }
    private var editingID: PlannerTask.ID? { app.plannerDraft.editingID }

    init(app: AppModel) {
        self.app = app
        planner = app.planner
    }

    private var calendar: Calendar { .current }
    private var today: Date { calendar.startOfDay(for: app.now) }
    private var tasks: [PlannerTask] { planner.visibleTasks(in: scope, at: app.now, calendar: calendar) }
    private var tooLong: Bool {
        app.plannerDraft.title.trimmingCharacters(in: .whitespacesAndNewlines).count > PlannerModel.titleLimit
    }
    private var canSave: Bool { !tooLong && !app.plannerDraft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !dictation.isListening }
    private var canStartFocus: Bool {
        !app.clock.isRunning && app.stopwatchStarted == nil &&
            (app.clock.pausedRemaining <= 0 || app.clock.pausedRemaining >= app.clock.duration)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            heading
            if planner.storage.issue != nil {
                CollectionRecoveryView(app: app, storage: planner.storage, reload: planner.reload, recover: planner.recover)
            } else {
                taskList
            }
        }
    }

    private var taskList: some View {
        VStack(alignment: .leading, spacing: 11) {
            scopeBar
            if scope != .completed || editingID != nil { composer }
            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        if tasks.isEmpty {
                            emptyList
                        } else if scope == .week {
                            weekList
                        } else {
                            ForEach(tasks, content: taskRow)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 1)
                }
                .id(scope)
                .transition(app.islandPreferences.motion.pageTransition(enabled: animate))
            }
            .clipped()
        }
        .animation(app.islandPreferences.motion.pageAnimation(enabled: animate), value: scope)
        .onChange(of: dictation.isListening) { app.plannerDictationActive = $0 }
        .onChange(of: app.expanded) { open in
            if !open {
                dictation.cancel()
                app.plannerDictationActive = false
                titleFocused = false
            }
        }
        .onDisappear {
            dictation.cancel()
            app.plannerDictationActive = false
        }
        .confirmationDialog(app.text("حذف المهمة؟", "Delete task?"), isPresented: deletionPresented, presenting: pendingDelete) { task in
            Button(app.text("حذف", "Delete"), role: .destructive) {
                planner.remove(id: task.id)
                if planner.storage.issue == nil, editingID == task.id { resetDraft() }
                pendingDelete = nil
            }
        } message: { task in
            Text(task.title)
        }
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(app.text("المهام", "Tasks")).font(.system(size: 23, weight: .semibold, design: .rounded))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if planner.storage.issue == nil {
                let todayCount = planner.visibleTasks(in: .today, at: app.now, calendar: calendar).count
                let completedSince = calendar.date(byAdding: .day, value: -6, to: today) ?? today
                let weekCount = planner.tasks.count { ($0.completedAt ?? .distantPast) >= completedSince }
                HStack(spacing: 12) {
                    Text(app.text("\(todayCount) مستحقة", "\(todayCount) due"))
                        .accessibilityLabel(app.text("\(todayCount) مستحقة اليوم أو قبله", "\(todayCount) due today or earlier"))
                    Text(app.text("\(weekCount) مكتملة خلال ٧ أيام", "\(weekCount) done in 7 days"))
                }
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(NotchestPalette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }

    private var scopeBar: some View {
        HStack(spacing: 3) {
            ForEach(PlannerScope.allCases) { item in
                let selected = item == scope
                Button { app.plannerScope = item } label: {
                    HStack(spacing: 5) {
                        Image(systemName: scopeIcon(item))
                        Text(scopeTitle(item))
                    }
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? .white : NotchestPalette.secondary)
                        .frame(maxWidth: .infinity, minHeight: 29)
                        .background {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(selected ? NotchestPalette.mint.opacity(contrast == .increased ? 0.36 : 0.18) : .clear)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(NotchestPressStyle())
                .accessibilityLabel(scopeTitle(item))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .notchestPanel(cornerRadius: 12)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: editingID == nil ? "plus.circle" : "pencil.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(titleFocused ? NotchestPalette.mint : NotchestPalette.secondary)
                    .accessibilityHidden(true)
                TextField(editingID == nil ? app.text("أضف مهمة…", "Add a task…") : app.text("عنوان المهمة", "Task title"), text: $app.plannerDraft.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($titleFocused)
                    .onSubmit { if canSave { saveDraft() } }
                    .frame(minWidth: 55)
                Button {
                    if dictation.isListening {
                        dictation.stop()
                    } else {
                        dictation.start(arabic: app.arabic) { spokenTitle in
                            app.plannerDraft.title = spokenTitle
                            titleFocused = true
                        }
                    }
                } label: {
                    Image(systemName: dictation.isListening ? "stop.circle.fill" : "mic")
                        .foregroundStyle(dictation.isListening ? NotchestPalette.coral : NotchestPalette.secondary)
                        .frame(width: 27, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NotchestPressStyle())
                .accessibilityLabel(dictation.isListening ? app.text("إيقاف الإملاء", "Stop dictation") : app.text("إملاء عنوان المهمة", "Dictate task title"))
                .help(dictation.isListening ? app.text("إيقاف الإملاء", "Stop dictation") : app.text("إملاء عنوان المهمة", "Dictate task title"))
                dateMenu
                if editingID != nil {
                    Button(app.text("إلغاء", "Cancel"), action: resetDraft).buttonStyle(.plain)
                        .foregroundStyle(NotchestPalette.secondary)
                }
                Button(action: saveDraft) {
                    Text(editingID == nil ? app.text("إضافة", "Add") : app.text("حفظ", "Save"))
                        .fontWeight(.semibold)
                        .fixedSize()
                        .frame(minWidth: 45, minHeight: 28)
                        .padding(.horizontal, 3)
                        .foregroundStyle(canSave ? NotchestPalette.ink : NotchestPalette.secondary)
                        .background(canSave ? NotchestPalette.mint : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(NotchestPressStyle())
                .disabled(!canSave)
            }
            if tooLong {
                Text(app.text("اختصر العنوان إلى 300 حرف أو أقل.", "Shorten the title to 300 characters or fewer."))
                    .foregroundStyle(.orange)
            }
            if choosingDate {
                DatePicker(app.text("موعد المهمة", "Due date"), selection: Binding(
                    get: { dueDate ?? today },
                    set: { app.plannerDraft.dueDate = calendar.startOfDay(for: $0) }
                ), displayedComponents: .date)
                .datePickerStyle(.field)
                .controlSize(.small)
            }
            if let message = dictation.message {
                Text(message.resolved(arabicUI: app.arabic)).font(.system(size: 10))
                    .foregroundStyle(NotchestPalette.secondary)
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .notchestPanel(cornerRadius: 12, tint: titleFocused || editingID != nil ? NotchestPalette.mint : nil)
    }

    private var dateMenu: some View {
        Menu {
            Button(app.text("بلا موعد", "No date")) { app.plannerDraft.dueDate = nil; choosingDate = false }
            Button(app.text("اليوم", "Today")) { app.plannerDraft.dueDate = today; choosingDate = false }
            Button(app.text("غدًا", "Tomorrow")) { app.plannerDraft.dueDate = calendar.date(byAdding: .day, value: 1, to: today); choosingDate = false }
            Button(app.text("اختيار تاريخ…", "Choose date…")) { app.plannerDraft.dueDate = dueDate ?? today; choosingDate = true }
        } label: {
            Label(dueDate.map { displayDate($0) } ?? app.text("بلا موعد", "No date"), systemImage: "calendar")
                .foregroundStyle(dueDate == nil ? NotchestPalette.secondary : NotchestPalette.mint)
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(app.text("تغيير موعد المهمة", "Change task due date"))
    }

    @ViewBuilder private var weekList: some View {
        let cutoff = calendar.date(byAdding: .day, value: 7, to: today) ?? today
        let upcoming = tasks.filter { ($0.dueDate ?? .distantFuture) < cutoff }
        let later = tasks.filter { ($0.dueDate ?? .distantFuture) >= cutoff }
        let grouped = Dictionary(grouping: upcoming) { calendar.startOfDay(for: $0.dueDate ?? today) }
        ForEach(grouped.keys.sorted(), id: \.self) { day in
            sectionHeading(displayDate(day))
            ForEach(grouped[day, default: []], content: taskRow)
        }
        if !later.isEmpty {
            sectionHeading(app.text("لاحقًا", "Later"))
            ForEach(later, content: taskRow)
        }
    }

    private func sectionHeading(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold))
            .foregroundStyle(NotchestPalette.secondary)
            .padding(.leading, 4).padding(.top, 3)
            .accessibilityAddTraits(.isHeader)
    }

    private func taskRow(_ task: PlannerTask) -> some View {
        let done = task.completedAt != nil
        let completionLabel = done ? app.text("إعادة فتح المهمة", "Reopen task") : app.text("إكمال المهمة", "Complete task")
        return HStack(spacing: 8) {
            Button {
                planner.setCompleted(!done, id: task.id)
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? NotchestPalette.mint : NotchestPalette.secondary)
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 29, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(NotchestPressStyle())
            .accessibilityLabel(completionLabel)
            .accessibilityHint(task.title)
            .help(completionLabel)
            VStack(alignment: .leading, spacing: 3) {
                Text(task.title).font(.system(size: 12, weight: .semibold))
                    .strikethrough(done)
                    .foregroundStyle(done ? NotchestPalette.secondary : .white)
                    .lineLimit(2)
                if let date = task.completedAt ?? task.dueDate {
                    let isOverdue = !done && date < today
                    let label = isOverdue ? app.text("متأخرة · \(displayDate(date))", "Overdue · \(displayDate(date))") : displayDate(date)
                    Text(label)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(isOverdue ? NotchestPalette.amber : NotchestPalette.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !done {
                Button { app.startFocus(for: task) } label: {
                    Image(systemName: "timer")
                        .foregroundStyle(canStartFocus ? NotchestPalette.mint : NotchestPalette.secondary.opacity(0.45))
                        .frame(width: 29, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NotchestPressStyle())
                .disabled(!canStartFocus)
                .accessibilityLabel(app.text("التركيز على المهمة", "Focus on task"))
                .accessibilityHint(task.title)
                .help(canStartFocus ? app.text("التركيز على المهمة", "Focus on task") :
                    app.text("أنهِ جلسة التركيز الحالية أولًا.", "Finish the current focus session first."))
            }
            Menu {
                if !done {
                    Button(app.text("إرسال نسخة إلى تذكيرات Apple", "Send a copy to Apple Reminders")) {
                        exporting.insert(task.id)
                        app.tools.addReminder(title: task.title, dueDate: task.dueDate) { _ in
                            exporting.remove(task.id)
                        }
                    }.disabled(exporting.contains(task.id))
                    Divider()
                }
                Button(app.text("تعديل المهمة", "Edit task")) { edit(task) }
                Button(app.text("حذف المهمة…", "Delete task…"), role: .destructive) { pendingDelete = task }
            } label: {
                Image(systemName: "ellipsis").frame(width: 18, height: 24)
                    .foregroundStyle(NotchestPalette.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(app.text("خيارات المهمة", "Task options"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .notchestPanel(cornerRadius: 10, tint: editingID == task.id ? NotchestPalette.mint : nil)
        .notchestHover(radius: 10)
    }

    private var emptyList: some View {
        HStack(spacing: 9) {
            Image(systemName: scopeIcon(scope)).foregroundStyle(NotchestPalette.mint)
            Text(emptyMessage).foregroundStyle(NotchestPalette.secondary)
        }
        .font(.system(size: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .notchestPanel(cornerRadius: 11)
    }

    private var emptyMessage: String {
        switch scope {
        case .today: return app.text("لا توجد مهام مستحقة اليوم.", "Nothing due today.")
        case .inbox: return app.text("تظهر هنا المهام بلا موعد.", "Tasks without a date appear here.")
        case .week: return app.text("لا توجد مهام قادمة.", "Nothing scheduled yet.")
        case .completed: return app.text("تظهر هنا المهام التي أنهيتها.", "Completed tasks appear here.")
        }
    }

    private func scopeTitle(_ scope: PlannerScope) -> String {
        switch scope {
        case .today: return app.text("اليوم", "Today")
        case .inbox: return app.text("الواردة", "Inbox")
        case .week: return app.text("الأسبوع", "Week")
        case .completed: return app.text("المكتملة", "Done")
        }
    }

    private func scopeIcon(_ scope: PlannerScope) -> String {
        switch scope {
        case .today: return "sun.max"
        case .inbox: return "tray"
        case .week: return "calendar"
        case .completed: return "checkmark.circle"
        }
    }

    private var deletionPresented: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func displayDate(_ date: Date) -> String {
        if calendar.isDate(date, inSameDayAs: today) { return app.text("اليوم", "Today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
           calendar.isDate(date, inSameDayAs: tomorrow) { return app.text("غدًا", "Tomorrow") }
        return date.formatted(.dateTime.month(.abbreviated).day().locale(locale))
    }

    private func edit(_ task: PlannerTask) {
        app.plannerDraft = PlannerDraft(title: task.title, dueDate: task.dueDate, editingID: task.id)
        choosingDate = false
        titleFocused = true
    }

    private func saveDraft() {
        guard canSave else { return }
        let title = app.plannerDraft.title
        if let editingID {
            guard planner.update(id: editingID, title: title, dueDate: dueDate) else { return }
            if scope == .completed { resetDraft(); return }
        } else {
            guard planner.add(title: title, dueDate: dueDate) != nil else { return }
        }
        if let dueDate {
            app.plannerScope = calendar.startOfDay(for: dueDate) <= today ? .today : .week
        } else {
            app.plannerScope = .inbox
        }
        resetDraft()
    }

    private func resetDraft() {
        dictation.cancel()
        titleFocused = false
        app.plannerDraft = PlannerDraft()
        choosingDate = false
    }
}
