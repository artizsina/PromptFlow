import SwiftUI

struct CaptionSourcePicker: View {
    let hasVideo: Bool
    let hasScript: Bool
    let isWorking: Bool
    let useScript: () -> Void
    let autoCaption: () -> Void
    let autoSync: () -> Void
    let importSRT: () -> Void
    let importWebVTT: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button(action: autoCaption) { Label("Auto Caption", systemImage: "waveform.badge.mic") }.buttonStyle(.borderedProminent).disabled(!hasVideo || isWorking)
                Button(action: useScript) { Label("Use Prompter Script", systemImage: "text.page") }.disabled(!hasScript || isWorking)
                Button(action: autoSync) { Label("Auto-Sync", systemImage: "arrow.triangle.2.circlepath") }.disabled(!hasVideo || !hasScript || isWorking)
                Menu { Button("Import Existing SRT", action: importSRT); Button("Import Existing WebVTT", action: importWebVTT) } label: { Label("Import Subtitles", systemImage: "captions.bubble") }
            }.buttonStyle(.bordered).controlSize(.regular).padding(.horizontal, 14)
        }.padding(.vertical, 10).background(StudioTheme.panel)
    }
}
