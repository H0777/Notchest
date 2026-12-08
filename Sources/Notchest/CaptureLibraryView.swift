import ImageIO
import SwiftUI

struct CaptureLibraryView: View {
    @ObservedObject var app: AppModel
    @ObservedObject var tools: NativeTools

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(app.text("لقطات Notchest", "Notchest captures"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    tools.screenshot { _ in app.select(.tools) }
                } label: {
                    Label(app.text("لقطة جديدة", "New capture"), systemImage: "camera.viewfinder")
                }
                .controlSize(.small)
            }
            if tools.savedCaptures.isEmpty {
                Text(app.text("ستظهر هنا اللقطات التي تأخذها من Notchest.", "Screenshots taken through Notchest appear here."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], spacing: 10) {
                ForEach(tools.savedCaptures) { capture in
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            if !NSWorkspace.shared.open(capture.url) {
                                app.showToast(app.text("لم تعد اللقطة متاحة.", "The screenshot is no longer available."))
                                tools.loadCaptures()
                            }
                        } label: {
                            CaptureThumbnail(url: capture.url)
                        }
                        .buttonStyle(.plain)
                        .help(app.text("فتح اللقطة", "Open screenshot"))
                        .accessibilityLabel(app.text("فتح اللقطة", "Open screenshot"))
                        Text(capture.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? capture.url.lastPathComponent)
                            .font(.system(size: 10)).lineLimit(1)
                        HStack(spacing: 11) {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([capture.url])
                            } label: { Image(systemName: "folder") }
                            .help(app.text("عرض في Finder", "Show in Finder"))
                            .accessibilityLabel(app.text("عرض في Finder", "Show in Finder"))
                            Button {
                                app.addFiles([capture.url])
                                if app.shelf.contains(where: { $0.url.standardizedFileURL == capture.url.standardizedFileURL }) {
                                    app.select(.shelf)
                                }
                            } label: { Image(systemName: "tray.and.arrow.down") }
                            .help(app.text("إضافة إلى الرف", "Add to Shelf"))
                            .accessibilityLabel(app.text("إضافة إلى الرف", "Add to Shelf"))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(notchestAccent)
                    }
                    .padding(9)
                    .notchestPanel(cornerRadius: 12)
                }
            }
        }
        .onAppear(perform: tools.loadCaptures)
    }
}

private struct CaptureThumbnail: View {
    let url: URL
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(.quaternary)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable().scaledToFit()
            } else {
                Image(systemName: "photo")
                    .imageScale(.large).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .task(id: url) {
            let path = url
            let thumbnail = await Task.detached(priority: .utility) {
                guard let source = CGImageSourceCreateWithURL(path as CFURL, nil) else { return nil as CGImage? }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 320
                ]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            if !Task.isCancelled { image = thumbnail }
        }
    }
}
