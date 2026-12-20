import PhotosUI
import Speech
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct CaptionWorkspaceView: View {
    private enum ImportMode { case video, srt, webVTT }
    @Environment(\.modelContext) private var context
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Query(sort: \RecordingSession.createdAt, order: .reverse) private var sessions: [RecordingSession]
    @Query private var scripts: [StudioScript]
    @State private var playback = MediaPlaybackController()
    @State private var speech = SpeechTranscriptionService()
    @State private var editing = CaptionTimelineEditingService()
    @State private var preset = CaptionPreset.builtIns.first ?? CaptionPreset(name: "Clean Minimal")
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
    #if os(iOS)
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    #endif

    private var session: RecordingSession? { sessions.first { $0.id == environment.router.selectedRecordingSessionID } ?? sessions.first }
    private var linkedScript: StudioScript? { guard let id = session?.scriptID else { return nil }; return scripts.first { $0.id == id } }

    /// The whole workspace is taller than an iPhone, so it scrolls there instead of pushing the video off screen.
    @ViewBuilder private var workspace: some View {
        if sizeClass == .compact { ScrollView { panels } } else { panels }
    }

    private var panels: some View {
        VStack(spacing: 0) {
            CaptionMediaHeader(title: linkedScript?.title ?? "Caption Media", playback: playback, importProgress: importProgress, importVideo: chooseVideo, replaceVideo: chooseVideo, removeVideo: removeVideo)
            CaptionSourcePicker(hasVideo: playback.url != nil, hasScript: !(session?.scriptSnapshot.isEmpty ?? true), isWorking: isWorking, useScript: useScript, autoCaption: autoCaption, autoSync: autoSync, importSRT: { chooseSubtitle(.srt) }, importWebVTT: { chooseSubtitle(.webVTT) })
            if isWorking { HStack { ProgressView(value: speech.status == .transcribing ? speech.progress : nil); Button("Cancel") { workTask?.cancel(); speech.cancel(); isWorking = false; importProgress = nil } }.padding(.horizontal) }
            if let errorMessage { HStack { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(StudioTheme.warning); Spacer(); Button("Dismiss") { self.errorMessage = nil } }.padding(10).background(StudioTheme.panel) }
            CaptionEditorView(editing: editing, selectedSegmentID: $selectedSegmentID, selectedIDs: $selectedIDs, playhead: Binding(get: { playback.currentTime }, set: { playback.seek(to: $0) }), preset: $preset, timelineZoom: $timelineZoom) { playback.seek(to: $0) }
            let footer = sizeClass == .compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout())
            footer { Button("Reset Captions from Script", action: useScript).disabled(session?.scriptSnapshot.isEmpty ?? true); Button("Update Script from Captions") { showingScriptUpdate = true }.disabled(linkedScript == nil || editing.document.segments.isEmpty); if sizeClass != .compact { Spacer() }; Picker("Language", selection: $selectedLocaleIdentifier) { ForEach(speech.supportedLocales, id: \.identifier) { Text($0.localizedString(forIdentifier: $0.identifier) ?? $0.identifier).tag($0.identifier) } }.frame(maxWidth: 260) }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(StudioTheme.panel)
        }
    }

    var body: some View {
        workspace
        .navigationTitle("Captions")
        .onAppear(perform: loadSession)
        .onChange(of: session?.id) { loadSession() }
        .onChange(of: playback.currentTime) { _, time in selectedSegmentID = editing.document.segment(at: time)?.id }
        .onChange(of: editing.document) { _, _ in if let source = session?.captionSource, source != .none { saveTrack(source: source) } }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: importMode == .video ? [.movie] : [.plainText]) { result in handleImport(result) }
        .sheet(isPresented: $showingScriptUpdate) { ScriptUpdateConfirmationView(script: linkedScript?.body ?? "", captions: editing.document.orderedSegments.map(\.text).joined(separator: "\n")) { updateScript() } }
        .sheet(isPresented: $showingAutoCaptionSetup) { AutoCaptionSetupView(languageIdentifier: $selectedLocaleIdentifier, settings: segmentationSettings, locales: speech.supportedLocales) { settings in segmentationSettings = settings; preset.lineMode = settings.maxLines == 1 ? .oneLine : .twoLines; workTask?.cancel(); workTask = Task { await transcribe(alignToScript: false) } } }
        #if os(iOS)
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .videos)
        .onChange(of: photoItem) { _, item in guard let item else { return }; workTask?.cancel(); workTask = Task { await importPhoto(item) } }
        #endif
    }

    private func loadSession() {
        guard let session else { editing.load(CaptionDocument()); playback.removeMedia(); return }
        editing.load(session.captionTrack?.document ?? CaptionDocument())
        selectedSegmentID = editing.document.orderedSegments.first?.id; selectedIDs = []
        if let url = session.videoURL { playback.load(ImportedMedia(url: url, duration: session.duration, hasAudio: true)) }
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
            let target = session ?? RecordingSession(videoReference: media.url.path, duration: media.duration)
            target.videoReference = media.url.path; target.duration = media.duration
            if session == nil { context.insert(target); environment.router.selectedRecordingSessionID = target.id }
            try context.save(); playback.load(media); editing.load(target.captionTrack?.document ?? CaptionDocument())
        } catch { errorMessage = error.localizedDescription }
        importProgress = nil; isWorking = false
    }
    #if os(iOS)
    private func importPhoto(_ item: PhotosPickerItem) async {
        isWorking = true; importProgress = 0.05
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { throw MediaImportError.unreadable }
            importProgress = 0.2
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            try data.write(to: temporary, options: .atomic)
            await importVideo(temporary)
        } catch { errorMessage = error.localizedDescription; importProgress = nil; isWorking = false }
        photoItem = nil
    }
    #endif
    private func importSubtitle(_ url: URL, mode: ImportMode) {
        let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { let text = try String(contentsOf: url, encoding: .utf8); let imported = mode == .srt ? CaptionSubtitleParser().parseSRT(text) : CaptionSubtitleParser().parseWebVTT(text); editing.load(CaptionDocument(segments: imported.orderedSegments.map { segment in var value = segment; value.source = .importedSubtitle; return value })); saveTrack(source: mode == .srt ? .importedSRT : .importedWebVTT) } catch { errorMessage = error.localizedDescription }
    }
    private func useScript() { guard let session, !session.scriptSnapshot.isEmpty else { return }; let timed = ScriptCaptionTimingService().makeCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents); editing.load(CaptionSegmentationService().segment(document: timed, settings: segmentationSettings, source: .prompterScript)); saveTrack(source: .prompterScript) }
    private func autoCaption() { showingAutoCaptionSetup = true }
    private func autoSync() { workTask?.cancel(); workTask = Task { await transcribe(alignToScript: true) } }
    private func transcribe(alignToScript: Bool) async {
        guard let session, let videoURL = session.videoURL else { return }; isWorking = true; errorMessage = nil
        session.transcriptionStatus = .transcribing
        if alignToScript { session.alignmentStatus = .aligning }
        try? context.save()
        do {
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined { _ = await speech.requestAuthorization() }
            let audioURL = try await MediaImportService().extractAudio(from: videoURL)
            let transcript = try await speech.transcribeAudio(at: audioURL, locale: Locale(identifier: selectedLocaleIdentifier))
            session.rawTranscript = transcript
            if alignToScript {
                let scriptDocument = ScriptCaptionTimingService().makeCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents)
                let recognized = transcript.orderedSegments.flatMap(\.timedWords)
                let alignment = ScriptAlignmentService().align(scriptDocument: scriptDocument, recognizedWords: recognized)
                editing.load(CaptionSegmentationService().segment(document: alignment.document, settings: segmentationSettings, source: .prompterScript)); session.alignmentStatus = alignment.unalignedWordCount == 0 ? .aligned : .needsReview; saveTrack(source: .alignedPrompterScript)
            } else { editing.load(CaptionSegmentationService().segment(document: transcript, settings: segmentationSettings, source: .autoCaption)); saveTrack(source: .speechRecognition) }
            session.transcriptionStatus = .completed; try? context.save()
        } catch { session.transcriptionStatus = speech.status; if alignToScript { session.alignmentStatus = speech.status == .cancelled ? .notRequested : .failed }; errorMessage = error.localizedDescription; try? context.save() }
        isWorking = false
    }
    private func saveTrack(source: CaptionSource) { guard let session else { return }; let existing = session.captionTrack; session.captionTrack = CaptionTrack(id: existing?.id ?? UUID(), videoID: session.id, source: source, document: editing.document, languageCode: selectedLocaleIdentifier, createdAt: existing?.createdAt ?? .now, modifiedAt: .now); try? context.save() }
    private func removeVideo() { playback.removeMedia(); session?.videoReference = nil; session?.duration = 0; try? context.save() }
    private func updateScript() { guard let script = linkedScript else { return }; script.body = editing.document.orderedSegments.map(\.text).joined(separator: "\n"); script.modifiedAt = .now; script.project?.modifiedAt = .now; try? context.save(); showingScriptUpdate = false }
}

private struct ScriptUpdateConfirmationView: View {
    @Environment(\.dismiss) private var dismiss
    let script: String; let captions: String; let confirm: () -> Void
    var body: some View { VStack(alignment: .leading, spacing: 16) { Text("Update Script from Captions?").font(StudioType.sectionTitle); Text("This explicit action replaces the linked script. Caption editing never changes it automatically.").foregroundStyle(.secondary); ViewThatFits(in: .horizontal) { HStack { comparison("Current Script", script); comparison("Caption Transcript", captions) }; VStack { comparison("Current Script", script); comparison("Caption Transcript", captions) } }.frame(minHeight: 260); HStack { Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction); Spacer(); Button("Replace Script", role: .destructive) { confirm(); dismiss() }.keyboardShortcut(.defaultAction) } }.padding(20).frame(idealWidth: 700, idealHeight: 480) }
    private func comparison(_ title: String, _ text: String) -> some View { VStack(alignment: .leading) { Text(title).font(.headline); ScrollView { Text(text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }.padding(10).background(StudioTheme.panel, in: RoundedRectangle(cornerRadius: 8)) } }
}
