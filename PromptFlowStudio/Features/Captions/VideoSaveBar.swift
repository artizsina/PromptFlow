import SwiftUI

struct VideoSaveBar: View {
    private enum SaveState: Equatable { case ready, saving, saved, failed(String) }
    let url: URL
    @State private var state: SaveState = .ready

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button(action: save) { Label(title, systemImage: state == .saved ? "checkmark" : "square.and.arrow.down").frame(maxWidth: .infinity, minHeight: 32) }
                    .buttonStyle(.borderedProminent).disabled(state == .saving || state == .saved)
                ShareLink(item: url) { Label("Share Video", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.bordered)
            }.lineLimit(1)
            if case let .failed(message) = state { Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(StudioTheme.warning) }
        }
    }

    private var title: String { switch state { case .saving: "Saving…"; case .saved: "Saved to Photos"; case .ready, .failed: "Save to Photos" } }
    private func save() {
        state = .saving
        Task { do { try await VideoLibrarySaver().save(url); state = .saved } catch { state = .failed(error.localizedDescription) } }
    }
}
