import SwiftUI

struct ProjectBookmarksView: View {
    @ObservedObject var app: AppModel
    @ObservedObject var bookmarks: ProjectBookmarks
    @State private var issue: ProjectBookmarks.ValidationError?
    @FocusState private var addressFocused: Bool
    private var draft: ProjectBookmarkDraft { app.bookmarkDraft }

    var body: some View {
        if bookmarks.storage.issue != nil {
            CollectionRecoveryView(app: app, storage: bookmarks.storage, reload: bookmarks.reload, recover: bookmarks.recover)
        } else {
            list
        }
    }

    private var list: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 9) {
                Text(draft.editingID == nil ? app.text("إضافة رابط", "Add a link") : app.text("تعديل الرابط", "Edit link"))
                    .font(.system(size: 12, weight: .semibold))
                HStack(spacing: 8) {
                    TextField(app.text("العنوان (اختياري)", "Title (optional)"), text: $app.bookmarkDraft.title)
                        .frame(maxWidth: 140)
                    TextField(app.text("رابط الموقع", "Website URL"), text: $app.bookmarkDraft.address)
                        .environment(\.layoutDirection, .leftToRight)
                        .focused($addressFocused)
                        .onSubmit(save)
                    Button(app.text("حفظ", "Save"), action: save)
                        .disabled(draft.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if draft.editingID != nil {
                        Button(app.text("إلغاء", "Cancel"), action: reset)
                    }
                }
                .controlSize(.small)
                if let issue {
                    Text(message(for: issue)).font(.system(size: 11)).foregroundStyle(.orange)
                }
            }
            .padding(13)
            .notchestPanel(cornerRadius: 13)
            if bookmarks.items.isEmpty {
                Text(app.text("ستظهر روابط المشاريع والمراجع هنا.", "Your project links and references appear here."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(9)
            }
            ForEach(bookmarks.items) { item in
                HStack(spacing: 10) {
                    Button {
                        if !NSWorkspace.shared.open(item.url) {
                            app.showToast(app.text("تعذّر فتح الرابط.", "Could not open this link."))
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "bookmark").foregroundStyle(notchestAccent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).lineLimit(1)
                                Text(item.url.host ?? "").font(.system(size: 10)).foregroundStyle(.secondary)
                                    .environment(\.layoutDirection, .leftToRight)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .help(app.text("فتح في المتصفح", "Open in browser"))
                    Button {
                        app.bookmarkDraft = ProjectBookmarkDraft(title: item.title, address: item.url.absoluteString, editingID: item.id)
                        issue = nil
                        addressFocused = true
                    } label: { Image(systemName: "pencil") }
                    .help(app.text("تعديل الرابط", "Edit link"))
                    .accessibilityLabel(app.text("تعديل الرابط", "Edit link"))
                    Button {
                        bookmarks.remove(item)
                        if bookmarks.storage.issue == nil, draft.editingID == item.id { reset() }
                    } label: { Image(systemName: "trash") }
                    .help(app.text("إزالة الرابط", "Remove link"))
                    .accessibilityLabel(app.text("إزالة الرابط", "Remove link"))
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .padding(12)
                .notchestPanel(cornerRadius: 11)
            }
        }
    }

    private func save() {
        do {
            try bookmarks.save(title: draft.title, address: draft.address, editing: draft.editingID)
            reset()
        } catch let validation as ProjectBookmarks.ValidationError {
            issue = validation
        } catch {
            app.showToast(app.text("تعذّر حفظ الرابط.", "Could not save the link."))
        }
    }

    private func reset() {
        addressFocused = false
        app.bookmarkDraft = ProjectBookmarkDraft()
        issue = nil
    }

    private func message(for error: ProjectBookmarks.ValidationError) -> String {
        switch error {
        case .invalidURL: return app.text("أدخل رابط موقع صالحًا يبدأ بـ HTTP أو HTTPS.", "Enter a valid HTTP or HTTPS address.")
        case .duplicateURL: return app.text("هذا الرابط محفوظ بالفعل.", "This link is already saved.")
        case .noLongerAvailable: return app.text("لم يعد هذا الرابط متاحًا للتعديل.", "This link is no longer available to edit.")
        }
    }
}
