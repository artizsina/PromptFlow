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
    @State private var pendingReplacement: (() -> Void)?
    @State private var takeToDelete: RecordingSession?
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
            if !sessions.isEmpty { takePicker }
            CaptionMediaHeader(title: linkedScript.map { $0.project?.title ?? $0.title } ?? "Caption Media", playback: playback, importProgress: importProgress, importVideo: chooseVideo, replaceVideo: chooseVideo, removeVideo: removeVideo)
            CaptionSourcePicker(hasVideo: playback.url != nil, hasScript: !(session?.scriptSnapshot.isEmpty ?? true), isWorking: isWorking, useScript: { confirmReplacement(useScript) }, autoCaption: { confirmReplacement(autoCaption) }, autoSync: { confirmReplacement(autoSync) }, importSRT: { confirmReplacement { chooseSubtitle(.srt) } }, importWebVTT: { confirmReplacement { chooseSubtitle(.webVTT) } })
            if isWorking { HStack { ProgressView(value: speech.status == .transcribing ? speech.progress : nil); Button("Cancel") { workTask?.cancel(); speech.cancel(); isWorking = false; importProgress = nil } }.padding(.horizontal) }
            if let errorMessage { HStack { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(StudioTheme.warning); Spacer(); Button("Dismiss") { self.errorMessage = nil } }.padding(10).background(StudioTheme.panel) }
            CaptionEditorView(editing: editing, selectedSegmentID: $selectedSegmentID, selectedIDs: $selectedIDs, playhead: Binding(get: { playback.currentTime }, set: { playback.seek(to: $0) }), preset: $preset, timelineZoom: $timelineZoom) { playback.seek(to: $0) }
            let footer = sizeClass == .compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout())
            footer { Button("Reset Captions from Script") { confirmReplacement(useScript) }.disabled(session?.scriptSnapshot.isEmpty ?? true); Button("Update Script from Captions") { showingScriptUpdate = true }.disabled(linkedScript == nil || editing.document.segments.isEmpty); if sizeClass != .compact { Spacer() }; Picker("Language", selection: $selectedLocaleIdentifier) { ForEach(speech.supportedLocales, id: \.identifier) { Text($0.localizedString(forIdentifier: $0.identifier) ?? $0.identifier).tag($0.identifier) } }.frame(maxWidth: 260) }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(StudioTheme.panel)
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
        .sheet(isPresented: $showingAutoCaptionSetup) { autoCaptionSetup }
        .confirmationDialog("Replace the current captions?", isPresented: Binding(get: { pendingReplacement != nil }, set: { if !$0 { pendingReplacement = nil } }), titleVisibility: .visible) {
            Button("Replace Captions", role: .destructive) { let action = pendingReplacement; pendingReplacement = nil; action?() }
            Button("Cancel", role: .cancel) { pendingReplacement = nil }
        } message: { Text("Your edited captions will be replaced. You can still use Undo afterwards.") }
        .confirmationDialog("Delete this take?", isPresented: Binding(get: { takeToDelete != nil }, set: { if !$0 { takeToDelete = nil } }), titleVisibility: .visible) {
            Button("Delete Take", role: .destructive) { if let take = takeToDelete { delete(take) }; takeToDelete = nil }
            Button("Cancel", role: .cancel) { takeToDelete = nil }
        } message: { Text("The video and its captions are removed from PromptFlow. Copies you saved to Photos are kept.") }
        #if os(iOS)
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .videos)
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
    private func useScript() { guard let session, !session.scriptSnapshot.isEmpty else { return }; let timed = ScriptCaptionTimingService().makeCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents); editing.replaceAll(with: CaptionSegmentationService().segment(document: timed, settings: segmentationSettings, source: .prompterScript)); saveTrack(source: .prompterScript) }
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
    private func removeVideo() { playback.removeMedia(); if let url = session?.videoURL { try? FileManager.default.removeItem(at: url) }; session?.videoReference = nil; session?.duration = 0; persist() }
    private func updateScript() { guard let script = linkedScript else { return }; script.body = editing.document.orderedSegments.map(\.text).joined(separator: "\n"); script.modifiedAt = .now; script.project?.modifiedAt = .now; persist(); showingScriptUpdate = false }
    /// Saves, and says so on screen when saving fails instead of hiding it.
    private func persist() { do { try context.save() } catch { errorMessage = "Your changes could not be saved: \(error.localizedDescription)" } }

    /// Asks first when a tap would replace captions that are already there.
    private func confirmReplacement(_ action: @escaping () -> Void) {
        if editing.document.segments.isEmpty { action() } else { pendingReplacement = action }
    }

    private var takePicker: some View {
        HStack {
            Menu {
                Picker("Take", selection: Binding(get: { session?.id }, set: { environment.router.selectedRecordingSessionID = $0 })) {
                    ForEach(sessions) { take in Text(takeTitle(take)).tag(Optional(take.id)) }
                }
            } label: {
                Label(session.map(takeTitle) ?? "Choose a Take", systemImage: "film.stack").lineLimit(1)
            }
            .disabled(isWorking)
            Text("\(sessions.count) \(sessions.count == 1 ? "take" : "takes")").font(StudioType.metadata).foregroundStyle(.secondary)
            Spacer()
            if let session { Button(role: .destructive) { takeToDelete = session } label: { Label("Delete Take", systemImage: "trash") }.labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).disabled(isWorking).accessibilityLabel("Delete this take") }
        }
        .padding(.horizontal, 14).padding(.vertical, 6).background(StudioTheme.panel)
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
