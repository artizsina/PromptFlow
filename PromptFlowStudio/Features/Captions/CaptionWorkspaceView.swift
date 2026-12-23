import AVFoundation
import PhotosUI
import Speech
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct CaptionWorkspaceView: View {
    private enum ImportMode { case video, srt, webVTT }
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var environment
    @Query(sort: \RecordingSession.createdAt, order: .reverse) private var sessions: [RecordingSession]
    @Query private var scripts: [StudioScript]
    @State private var playback = MediaPlaybackController()
    @State private var speech = SpeechTranscriptionService()
    @State private var editing = CaptionTimelineEditingService()
    @State private var preset = CaptionPreset.builtIns.first ?? CaptionPreset(name: "One Word")
    @State private var selectedSegmentID: UUID?
    @State private var selectedIDs: Set<UUID> = []
    @State private var timelineZoom = 1.0
    @State private var segmentationSettings = CaptionSegmentationSettings()
    @State private var showingAutoCaptionSetup = false
    @State private var importMode: ImportMode = .video
    @State private var showingImporter = false
    @State private var importProgress: Double?
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var selectedLocaleIdentifier = Locale.current.identifier
    @State private var showingScriptUpdate = false
    @State private var workTask: Task<Void, Never>?
    @State private var pendingReplacement: (() -> Void)?
    @State private var takeToDelete: RecordingSession?
    @State private var videoAspect: CGFloat = 9.0 / 16.0
    @State private var showingFineTune = false
    @State private var showingSubtitleExport = false
    @AppStorage("captionSize") private var captionSize = 1.0
    /// The open take's look and green screen, saved on the take itself.
    @State private var effects = VideoEffects()
    @AppStorage("captionStyleName") private var captionStyleName = CaptionPreset.builtIns.first?.name ?? ""
    #if os(iOS)
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    #endif

    private var session: RecordingSession? { sessions.first { $0.id == environment.router.selectedRecordingSessionID } ?? sessions.first }
    private var linkedScript: StudioScript? { guard let id = session?.scriptID else { return nil }; return scripts.first { $0.id == id } }

    private var hasScript: Bool { !(session?.scriptSnapshot.isEmpty ?? true) }
    private var hasCaptions: Bool { !editing.document.segments.isEmpty }
    /// The chosen style at the chosen size, as shown on the video and saved into it.
    private var shownPreset: CaptionPreset {
        var style = preset
        style.fontSize = preset.fontSize * captionSize
        // A green word would vanish with the background when the green is keyed out, so it turns yellow instead.
        if effects.keysToGreen && style.highlightColor.isGreenish { style.highlightColor = .yellow }
        if effects.keysToGreen && style.textColor.isGreenish { style.textColor = .white }
        return style
    }
    private var effectsBinding: Binding<VideoEffects> {
        Binding(get: { effects }, set: { value in
            effects = value
            if let session, session.videoEffects != value { session.videoEffects = value; persist() }
        })
    }
    private var isVoiceTake: Bool { playback.url?.pathExtension.lowercased() == "m4a" }

    private enum Tab: String, CaseIterable, Identifiable { case captions = "Captions", style = "Style", effects = "Effects"; var id: Self { self } }
    @State private var tab: Tab = .captions

    /// Laid out like the screen after recording: the take big at the top, a thin scrub bar,
    /// one row of tabs with a short panel for the chosen one, and Save Video at the bottom.
    private var panels: some View {
        GeometryReader { geometry in
            let panelHeight = max(140, geometry.size.height * 0.27)
            VStack(spacing: 10) {
                if playback.url != nil {
                    TakeStage(playback: playback, document: editing.document, preset: shownPreset, aspect: videoAspect, isVoice: isVoiceTake) {
                        takeMenu
                    } trailing: {
                        Text("\(CaptionTime.format(playback.currentTime)) / \(CaptionTime.format(playback.duration))")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule())
                    }
                    .layoutPriority(1)
                    ScrubBar(playback: playback).padding(.horizontal, 6)
                    if hasCaptions && !isWorking && errorMessage == nil {
                        tabRow
                        tabContent(height: panelHeight)
                        if !isVoiceTake, let url = playback.url {
                            SaveVideoButton(url: url, document: editing.document, preset: shownPreset, effects: effects)
                        }
                    } else {
                        ScrollView { status.padding(.vertical, 4) }.frame(height: panelHeight + 100)
                    }
                } else {
                    if !sessions.isEmpty { HStack { takeMenu; Spacer() } }
                    Spacer(minLength: 0)
                    status
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 10)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
    }

    /// No video yet, work in progress, a problem, or the choice of where captions come from.
    @ViewBuilder private var status: some View {
        VStack(alignment: .leading, spacing: 14) {
            if playback.url == nil { noVideo }
            if isWorking { HStack { ProgressView(value: speech.status == .transcribing ? speech.progress : nil); Button("Cancel") { workTask?.cancel(); speech.cancel(); isWorking = false; importProgress = nil } } }
            if let errorMessage { HStack(alignment: .top) { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(StudioTheme.warning); Spacer(); Button("Dismiss") { self.errorMessage = nil } }.padding(12).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14)) }
            if playback.url != nil && !isWorking && !hasCaptions { makeCaptions }
        }
    }

    /// The take's name and time in a chip on the video; opens the list of takes, Import and Delete.
    private var takeMenu: some View {
        Menu {
            Picker("Take", selection: Binding(get: { session?.id }, set: { environment.router.selectedRecordingSessionID = $0 })) {
                ForEach(sessions) { take in Text(takeTitle(take)).tag(Optional(take.id)) }
            }
            Divider()
            Button("Import a Video…", systemImage: "square.and.arrow.down", action: chooseVideo)
            if let session { Button("Delete This Take", systemImage: "trash", role: .destructive) { takeToDelete = session } }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "film.stack")
                Text(sessions.count == 1 ? "1 take" : "\(sessions.count) takes")
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).frame(height: 34).background(.black.opacity(0.45), in: Capsule())
        }
        .disabled(isWorking)
        .accessibilityLabel(session.map { "Take: \(takeTitle($0))" } ?? "Choose a take")
    }

    /// Captions, Style and Effects as chips, in the look of the style row.
    private var tabRow: some View {
        HStack(spacing: 8) {
            ForEach(tabs) { item in
                let selected = item == tab
                Button { tab = item } label: { Text(item.rawValue).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36) }
                    .buttonStyle(.plain)
                    .foregroundStyle(selected ? Color.black : Color.white)
                    .background(selected ? Color.white : Color.white.opacity(0.1), in: Capsule())
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// A voice recording has no picture, so it has no Effects or Save tab.
    private var tabs: [Tab] { isVoiceTake ? [.captions, .style] : Tab.allCases }

    private var noVideo: some View {
        VStack(spacing: 14) {
            Image(systemName: "video.badge.plus").font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
            Text("Record a take with the Prompter, or import a video, to add captions.").multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let importProgress { ProgressView(value: importProgress) { Text("Importing video…").font(.caption) } }
            else { Button(action: chooseVideo) { Label("Import Video", systemImage: "square.and.arrow.down") }.buttonStyle(.borderedProminent) }
        }.frame(maxWidth: .infinity).padding(24).background(StudioTheme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    /// Shown when a take has no captions yet: two plain choices for where the words come from.
    private var makeCaptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add captions").font(StudioType.sectionTitle)
            if hasScript {
                choice("From My Script", detail: "Uses the script you read, timed to the words as you said them.", systemImage: "text.page", prominent: true, action: useScript)
            }
            choice("From My Voice", detail: "Listens to the take and writes down what you said.", systemImage: "waveform", prominent: !hasScript, action: autoCaption)
            Menu {
                if hasScript { Button("Match My Script to My Voice", systemImage: "arrow.triangle.2.circlepath", action: autoSync) }
                Button("Import SRT File", systemImage: "doc") { chooseSubtitle(.srt) }
                Button("Import WebVTT File", systemImage: "doc") { chooseSubtitle(.webVTT) }
            } label: { Label("More ways", systemImage: "ellipsis.circle") }
        }
    }

    private func choice(_ title: String, detail: String, systemImage: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage).font(.title2).frame(width: 32)
                VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(detail).font(.callout).opacity(0.8) }
                Spacer()
            }.padding(14).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .foregroundStyle(prominent ? Color.white : Color.primary)
        .background(prominent ? Color.accentColor : StudioTheme.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    /// The controls of the chosen tab, in a short panel so the video stays big.
    @ViewBuilder private func tabContent(height: CGFloat) -> some View {
        switch tab {
        case .captions: captionLines(height: height)
        case .style:
            VStack(alignment: .leading, spacing: 14) {
                StyleRow(preset: $preset, showsCaptions: .constant(true), includesOff: false)
                CaptionSizeSlider(size: $captionSize).padding(.horizontal, 4)
            }
            .frame(height: height, alignment: .top)
        case .effects:
            ScrollView {
                if !isVoiceTake { VideoEffectsPicker(effects: effectsBinding, currentTime: playback.currentTime) { playback.seek(to: $0) } }
            }
            .frame(height: height)
        }
    }

    private func captionLines(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Tap a time to jump there, or edit the words.").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button { editing.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.labelStyle(.iconOnly).frame(width: 44, height: 44).disabled(!editing.canUndo)
                Menu {
                    Section("Start over") {
                        if hasScript { Button("From My Script", systemImage: "text.page") { confirmReplacement(useScript) } }
                        Button("From My Voice", systemImage: "waveform") { confirmReplacement(autoCaption) }
                        if hasScript { Button("Match My Script to My Voice", systemImage: "arrow.triangle.2.circlepath") { confirmReplacement(autoSync) } }
                        Button("Import Subtitle File", systemImage: "doc") { confirmReplacement { chooseSubtitle(.srt) } }
                    }
                    Section {
                        Button("Fine-Tune Timing and Style", systemImage: "slider.horizontal.3") { showingFineTune = true }
                        Button("Export Subtitle File", systemImage: "square.and.arrow.up") { showingSubtitleExport = true }
                        if linkedScript != nil { Button("Update Script from Captions", systemImage: "text.badge.checkmark") { showingScriptUpdate = true } }
                        if let url = playback.url { ShareLink(item: url) { Label("Share Video Without Captions", systemImage: "video") } }
                    }
                } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44) }.accessibilityLabel("Caption options")
            }
            ScrollViewReader { reader in
                ScrollView {
                    CaptionLineList(editing: editing, currentTime: playback.currentTime) { playback.seek(to: $0) }
                }
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onChange(of: selectedSegmentID) { _, id in if let id, playback.isPlaying { withAnimation { reader.scrollTo(id, anchor: .center) } } }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: height)
    }

    var body: some View {
        styled
        .sheet(isPresented: $showingFineTune) { fineTune }
        .sheet(isPresented: $showingSubtitleExport) { NavigationStack { CaptionExportView(document: editing.document).navigationTitle("Subtitle File").toolbar { Button("Done") { showingSubtitleExport = false } } } }
        .onChange(of: session?.id) { loadSession() }
        .onChange(of: playback.currentTime) { _, time in selectedSegmentID = editing.document.segment(at: time)?.id }
        .onChange(of: editing.document) { _, _ in if let source = session?.captionSource, source != .none { saveTrack(source: source) } }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: importMode == .video ? [.movie] : [.plainText]) { result in handleImport(result) }
        .sheet(isPresented: $showingScriptUpdate) { ScriptUpdateConfirmationView(script: linkedScript?.body ?? "", captions: editing.document.orderedSegments.map(\.text).joined(separator: "\n")) { updateScript() } }
        .sheet(isPresented: $showingAutoCaptionSetup) { autoCaptionSetup }
        .alert("Replace the current captions?", isPresented: Binding(get: { pendingReplacement != nil }, set: { if !$0 { pendingReplacement = nil } })) {
            Button("Replace Captions", role: .destructive) { let action = pendingReplacement; pendingReplacement = nil; action?() }
            Button("Cancel", role: .cancel) { pendingReplacement = nil }
        } message: { Text("Your edited captions will be replaced. You can still use Undo afterwards.") }
        .alert("Delete this take?", isPresented: Binding(get: { takeToDelete != nil }, set: { if !$0 { takeToDelete = nil } })) {
            Button("Delete Take", role: .destructive) { if let take = takeToDelete { delete(take) }; takeToDelete = nil }
            Button("Cancel", role: .cancel) { takeToDelete = nil }
        } message: { Text("The video and its captions are removed from SelfiePrompt. Copies you saved to Photos are kept.") }
        #if os(iOS)
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .videos, preferredItemEncoding: .current)
        .onChange(of: photoItem) { _, item in guard let item else { return }; workTask?.cancel(); workTask = Task { await importPhoto(item) } }
        #endif
    }

    private var autoCaptionSetup: some View {
        AutoCaptionSetupView(languageIdentifier: $selectedLocaleIdentifier, settings: segmentationSettings, locales: speech.supportedLocales, needsServer: { speech.needsServer(for: $0) }) { settings in
            segmentationSettings = settings; preset.lineMode = settings.maxLines == 1 ? .oneLine : .twoLines
            workTask?.cancel(); workTask = Task { await transcribe(alignToScript: false) }
        }
    }

    private func loadSession() {
        guard let session else { editing.load(CaptionDocument()); effects = VideoEffects(); playback.removeMedia(); return }
        editing.load(session.captionTrack?.document ?? CaptionDocument())
        selectedSegmentID = editing.document.orderedSegments.first?.id; selectedIDs = []
        effects = session.videoEffects; tab = .captions
        if let url = session.videoURL {
            playback.load(ImportedMedia(url: url, duration: session.duration, hasAudio: true))
            Task { if let aspect = await Self.aspectRatio(of: url) { videoAspect = aspect } }
        } else { playback.removeMedia() }
    }

    /// The shape of the video as it plays, so captions sit on the picture and not on black bars.
    private static func aspectRatio(of url: URL) async -> CGFloat? {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let shown = size.applying(transform)
        return abs(shown.height) > 0 ? abs(shown.width) / abs(shown.height) : nil
    }

    private var fineTune: some View {
        NavigationStack {
            CaptionEditorView(editing: editing, selectedSegmentID: $selectedSegmentID, selectedIDs: $selectedIDs, playhead: Binding(get: { playback.currentTime }, set: { playback.seek(to: $0) }), preset: $preset, timelineZoom: $timelineZoom) { playback.seek(to: $0) }
                .navigationTitle("Fine-Tune").toolbar { Button("Done") { showingFineTune = false } }
        }
    }
    private func chooseVideo() {
        importMode = .video
        #if os(iOS)
        showingPhotoPicker = true
        #else
        showingImporter = true
        #endif
    }
    private func chooseSubtitle(_ mode: ImportMode) { importMode = mode; showingImporter = true }
    private func handleImport(_ result: Result<URL, Error>) {
        switch result { case let .success(url): if importMode == .video { workTask?.cancel(); workTask = Task { await importVideo(url) } } else { importSubtitle(url, mode: importMode) }; case let .failure(error): errorMessage = error.localizedDescription }
    }
    private func importVideo(_ url: URL) async {
        isWorking = true; importProgress = 0
        do {
            let media = try await MediaImportService().importVideo(from: url) { value in await MainActor.run { importProgress = value } }
            // An imported video becomes a take of its own, so it never replaces the video of a take you already have.
            let target = RecordingSession(videoReference: media.url.path, duration: media.duration)
            context.insert(target)
            try context.save(); environment.router.selectedRecordingSessionID = target.id
            playback.load(media); editing.load(CaptionDocument())
        } catch { errorMessage = error.localizedDescription }
        importProgress = nil; isWorking = false
    }
    #if os(iOS)
    private func importPhoto(_ item: PhotosPickerItem) async {
        isWorking = true; importProgress = 0.05
        do {
            // Copied file to file, so a long 4K clip never has to fit in memory.
            guard let picked = try await item.loadTransferable(type: PickedMovie.self) else { throw MediaImportError.unreadable }
            importProgress = 0.2
            await importVideo(picked.url)
            try? FileManager.default.removeItem(at: picked.url)
        } catch { errorMessage = error.localizedDescription; importProgress = nil; isWorking = false }
        photoItem = nil
    }
    #endif
    private func importSubtitle(_ url: URL, mode: ImportMode) {
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { let text = try String(contentsOf: url, encoding: .utf8); let imported = mode == .srt ? CaptionSubtitleParser().parseSRT(text) : CaptionSubtitleParser().parseWebVTT(text); editing.replaceAll(with: CaptionDocument(segments: imported.orderedSegments.map { segment in var value = segment; value.source = .importedSubtitle; return value })); saveTrack(source: mode == .srt ? .importedSRT : .importedWebVTT) } catch { errorMessage = error.localizedDescription }
    }
    private func useScript() {
        guard let session, !session.scriptSnapshot.isEmpty else { return }
        var timed = ScriptCaptionTimingService().makeCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents)
        // Words heard while recording, the same ones the prompter lit up, time the script to your voice.
        let spoken = session.spokenWords
        if spoken.count >= 2 { timed = ScriptAlignmentService().align(scriptDocument: timed, recognizedWords: spoken).document }
        editing.replaceAll(with: CaptionSegmentationService().segment(document: timed, settings: segmentationSettings, source: .prompterScript))
        saveTrack(source: spoken.count >= 2 ? .alignedPrompterScript : .prompterScript)
    }
    private func autoCaption() { showingAutoCaptionSetup = true }
    private func autoSync() { workTask?.cancel(); workTask = Task { await transcribe(alignToScript: true) } }
    private func transcribe(alignToScript: Bool) async {
        guard let session, let videoURL = session.videoURL else { return }; isWorking = true; errorMessage = nil
        session.transcriptionStatus = .transcribing
        if alignToScript { session.alignmentStatus = .aligning }
        persist()
        do {
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined { _ = await speech.requestAuthorization() }
            let audioURL = try await MediaImportService().extractAudio(from: videoURL)
            defer { try? FileManager.default.removeItem(at: audioURL) }
            let transcript = try await speech.transcribeAudio(at: audioURL, locale: Locale(identifier: selectedLocaleIdentifier))
            session.rawTranscript = transcript
            if alignToScript {
                let scriptDocument = ScriptCaptionTimingService().makeCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents)
                let recognized = transcript.orderedSegments.flatMap(\.timedWords)
                let alignment = ScriptAlignmentService().align(scriptDocument: scriptDocument, recognizedWords: recognized)
                editing.replaceAll(with: CaptionSegmentationService().segment(document: alignment.document, settings: segmentationSettings, source: .prompterScript)); session.alignmentStatus = alignment.unalignedWordCount == 0 ? .aligned : .needsReview; saveTrack(source: .alignedPrompterScript)
            } else { editing.replaceAll(with: CaptionSegmentationService().segment(document: transcript, settings: segmentationSettings, source: .autoCaption)); saveTrack(source: .speechRecognition) }
            session.transcriptionStatus = .completed; persist()
        } catch { session.transcriptionStatus = speech.status; if alignToScript { session.alignmentStatus = speech.status == .cancelled ? .notRequested : .failed }; errorMessage = error.localizedDescription; persist() }
        isWorking = false
    }
    private func saveTrack(source: CaptionSource) { guard let session else { return }; let existing = session.captionTrack; session.captionTrack = CaptionTrack(id: existing?.id ?? UUID(), videoID: session.id, source: source, document: editing.document, languageCode: selectedLocaleIdentifier, createdAt: existing?.createdAt ?? .now, modifiedAt: .now); persist() }
    private func updateScript() { guard let script = linkedScript else { return }; script.body = editing.document.orderedSegments.map(\.text).joined(separator: "\n"); script.modifiedAt = .now; script.project?.modifiedAt = .now; persist(); showingScriptUpdate = false }
    /// Saves, and says so on screen when saving fails instead of hiding it.
    private func persist() { do { try context.save() } catch { errorMessage = "Your changes could not be saved: \(error.localizedDescription)" } }

    /// Asks first when a tap would replace captions that are already there.
    private func confirmReplacement(_ action: @escaping () -> Void) {
        if editing.document.segments.isEmpty { action() } else { pendingReplacement = action }
    }

    private var styled: some View {
        panels
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .navigationTitle("Captions")
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear { if let saved = CaptionPreset.builtIns.first(where: { $0.name == captionStyleName }) { preset = saved }; loadSession() }
        .onChange(of: preset.name) { _, name in captionStyleName = name }
        .onDisappear { playback.pause() }
        .onChange(of: isVoiceTake) { _, voice in if voice && tab == .effects { tab = .captions } }
        .onChange(of: effects, initial: true) { _, value in playback.setEffects(value) }
    }

    private func takeTitle(_ take: RecordingSession) -> String {
        let script = take.scriptID.flatMap { id in scripts.first { $0.id == id } }
        let name = script.map { $0.project?.title ?? $0.title } ?? "Imported Video"
        return "\(name) · \(take.createdAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
    }

    private func delete(_ take: RecordingSession) {
        if take.id == session?.id { playback.removeMedia() }
        if let url = take.videoURL { try? FileManager.default.removeItem(at: url) }
        if environment.router.selectedRecordingSessionID == take.id { environment.router.selectedRecordingSessionID = nil }
        context.delete(take); persist()
    }
}

#if os(iOS)
/// A picked video, received as a file rather than as data in memory.
private struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in SentTransferredFile(movie.url) } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}
#endif

private struct ScriptUpdateConfirmationView: View {
    @Environment(\.dismiss) private var dismiss
    let script: String; let captions: String; let confirm: () -> Void
    var body: some View { VStack(alignment: .leading, spacing: 16) { Text("Update Script from Captions?").font(StudioType.sectionTitle); Text("This explicit action replaces the linked script. Caption editing never changes it automatically.").foregroundStyle(.secondary); ViewThatFits(in: .horizontal) { HStack { comparison("Current Script", script); comparison("Caption Transcript", captions) }; VStack { comparison("Current Script", script); comparison("Caption Transcript", captions) } }.frame(minHeight: 260); HStack { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction); Spacer(); Button("Replace Script", role: .destructive) { confirm(); dismiss() }.keyboardShortcut(.defaultAction) } }.padding(20).frame(idealWidth: 700, idealHeight: 480) }
    private func comparison(_ title: String, _ text: String) -> some View { VStack(alignment: .leading) { Text(title).font(.headline); ScrollView { Text(text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }.padding(10).background(StudioTheme.panel, in: RoundedRectangle(cornerRadius: 8)) } }
}
