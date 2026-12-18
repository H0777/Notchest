import SwiftUI

struct CollectionRecoveryView<Item: Codable & Identifiable>: View {
    @ObservedObject var app: AppModel
    let storage: LocalCollection<Item>
    let reload: () -> Void
    let recover: (Bool) -> Void
    @State private var confirming = false

    private var message: String {
        switch storage.issue {
        case .unreadable:
            return app.text("تعذّرت قراءة القائمة. أوقفنا الحفظ لحماية الأصل. جرّب إعادة القراءة أو استعادة القائمة.",
                            "This list could not be read. Saving is paused to protect the original. Retry or recover the list.")
        case .changed:
            return app.text("تغيّرت القائمة في نسخة أخرى. أعد تحميلها قبل تعديلها.", "Another copy changed this list. Reload it before editing.")
        case .saveFailed, nil:
            return app.text("لم يكتمل الحفظ. أعد تحميل القائمة ثم حاول مجددًا.", "Saving failed. Reload the list and try again.")
        }
    }

    var body: some View {
        let backup = storage.canRestore
        let action = backup ? app.text("استعادة آخر نسخة سليمة", "Restore last good copy")
                            : app.text("بدء قائمة جديدة", "Start a new list")
        VStack(spacing: 12) {
            Label(message, systemImage: "exclamationmark.triangle")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(app.text("إعادة القراءة", "Reload"), action: reload)
                if storage.issue == .unreadable {
                    Button(action) { confirming = true }
                }
            }
        }
        .font(.system(size: 12))
        .padding(16)
        .frame(maxWidth: .infinity)
        .notchestPanel(cornerRadius: 12)
        .confirmationDialog(action, isPresented: $confirming, titleVisibility: .visible) {
            Button(action) { recover(backup) }
            Button(app.text("إلغاء", "Cancel"), role: .cancel) {}
        } message: {
            Text(app.text("سنحتفظ بنسخة محلية من البيانات غير المقروءة قبل المتابعة.", "Any unreadable data will be archived locally before continuing."))
        }
    }
}
