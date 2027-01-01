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
    /// What to keep of the take, while trimming; nil when nothing is being trimmed.
    @State private var cutPlan: VideoCutPlan?
    @State private var cutFrom: TimeInterval?
    @State private var confirmingCut = false
    @AppStorage("captionSize") private var captionSize = 1.0
    /// How much of the screen the tools panel takes, as you dragged it; 0 is the starting size.
    @AppStorage("editorPanelShare") private var panelShare = 0.0
    /// The video on the right and the tools on the left, after pulling the panel all the way up.
    @AppStorage("editorSplit") private var splitScreen = false
    /// The panel's height while its handle is being dragged.
    @State private var draggedPanelHeight: CGFloat?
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

    private enum Tab: String, CaseIterable, Identifiable {
        case words = "Words", style = "Style", effects = "Effects", trim = "Trim"
        var id: Self { self }
        var icon: String { switch self { case .words: "text.bubble"; case .style: "textformat"; case .effects: "wand.and.stars"; case .trim: "scissors" } }
    }
    @State private var tab: Tab = .words
    @FocusState private var editingLine: Bool

    /// The take as big as it can be, Back and Save above it, a thin scrub bar under it,
    /// then the chosen tool's panel and the Words, Style and Effects tools at the bottom.
    private var panels: some View {
        GeometryReader { geometry in
            let limits = panelLimits(for: geometry.size.height)
            let panelHeight = draggedPanelHeight ?? min(limits.upperBound, max(limits.lowerBound, panelShare > 0 ? geometry.size.height * panelShare : limits.lowerBound))
            let showsTools = hasCaptions && !isWorking && errorMessage == nil
            VStack(spacing: 10) {
                if playback.url != nil && showsTools && splitScreen {
                    topBar
                    // Tools on the left, the take on the right, each the full height.
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 10) {
                            splitHandle
                            GeometryReader { column in tabContent(height: max(120, column.size.height)) }
                            tabRow
                        }
                        .frame(maxWidth: .infinity)
                        VStack(spacing: 8) {
                            stage
                            timeRow
                        }
                        .frame(width: min(geometry.size.width * 0.4, 340))
                    }
                } else if playback.url != nil {
                    topBar
                    stage
                    timeRow
                    // A wide video leaves room over; the tools stay at the bottom, under your thumb.
                    Spacer(minLength: 0)
                    if showsTools {
                        panelHandle(height: panelHeight, limits: limits, total: geometry.size.height)
                        tabContent(height: panelHeight)
                        tabRow
                    } else {
                        ScrollView { status.padding(.vertical, 4) }.frame(height: panelHeight + 70)
                    }
                } else {
                    if !sessions.isEmpty { HStack { takeMenu; Spacer() } }
                    Spacer(minLength: 0)
                    status
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 8)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
    }

    private var stage: some View {
        TakeStage(playback: playback, document: editing.document, preset: shownPreset, aspect: videoAspect, isVoice: isVoiceTake, onCaptionTap: captionTapAction) {
            EmptyView()
        } trailing: {
            EmptyView()
        }
        .layoutPriority(1)
    }

    /// The smallest and largest the tools panel can be; the video keeps the rest.
    private func panelLimits(for total: CGFloat) -> ClosedRange<CGFloat> {
        let smallest = max(112, total * 0.1)
        return smallest...max(smallest, total * 0.6)
    }

    /// A bar to drag: up makes the tools taller and the video smaller, down the other way.
    /// Pulled past the top, the screen splits, with the video on the right. Double-tap goes back to the starting size.
    private func panelHandle(height: CGFloat, limits: ClosedRange<CGFloat>, total: CGFloat) -> some View {
        Capsule().fill(.white.opacity(0.45)).frame(width: 44, height: 5)
            .frame(maxWidth: .infinity, minHeight: 22).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    let start = panelShare > 0 ? min(limits.upperBound, max(limits.lowerBound, total * panelShare)) : limits.lowerBound
                    draggedPanelHeight = min(limits.upperBound, max(limits.lowerBound, start - value.translation.height))
                    if start - value.translation.height > limits.upperBound + 60 { draggedPanelHeight = nil; withAnimation(.snappy) { splitScreen = true } }
                }
                .onEnded { _ in
                    if let draggedPanelHeight, total > 0 { panelShare = Double(draggedPanelHeight / total) }
                    draggedPanelHeight = nil
                })
            .onTapGesture(count: 2) { withAnimation(.snappy) { panelShare = 0 } }
            .accessibilityElement().accessibilityLabel("Resize tools")
            .accessibilityAdjustableAction { direction in
                let step = 0.08
                switch direction {
                case .increment: panelShare = min(0.6, max(0.1, panelShare) + step)
                case .decrement: panelShare = max(0, panelShare - step)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Video on the Right") { splitScreen = true }
    }

    /// In split screen, a button to put the tools back under the video.
    private var splitHandle: some View {
        Button { withAnimation(.snappy) { splitScreen = false } } label: {
            Label("Video on Top", systemImage: "rectangle.split.1x2").font(.footnote.weight(.semibold))
                .padding(.horizontal, 12).frame(height: 30).background(.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Back on the left, Save on the right, and the take you are editing in the middle.
    private var topBar: some View {
        HStack(spacing: 8) {
            Button(action: goBack) {
                HStack(spacing: 4) { Image(systemName: "chevron.left").font(.body.weight(.bold)); Text("Back") }
                    .font(.body.weight(.semibold)).frame(minWidth: 72, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            takeMenu.layoutPriority(-1)
            Spacer(minLength: 0)
            if !isVoiceTake, let url = playback.url {
                SaveVideoButton(url: url, document: editing.document, preset: shownPreset, effects: effects, compact: true).disabled(isWorking)
            } else { Color.clear.frame(width: 72, height: 36) }
        }
    }

    /// Where you are in the take, with the time on either side of the bar instead of on the video.
    private var timeRow: some View {
        HStack(spacing: 10) {
            Text(CaptionTime.format(playback.currentTime))
            ScrubBar(playback: playback)
            Text(CaptionTime.format(playback.duration))
        }
        .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
        .padding(.horizontal, 4)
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

    /// The take's name in a chip; opens the list of takes, Import and Delete.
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
                Text(session.map(takeName) ?? (sessions.count == 1 ? "1 take" : "\(sessions.count) takes")).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).frame(height: 34).background(.white.opacity(0.12), in: Capsule())
        }
        .disabled(isWorking)
        .accessibilityLabel(session.map { "Take: \(takeTitle($0)). \(sessions.count == 1 ? "1 take" : "\(sessions.count) takes")" } ?? "Choose a take")
    }

    /// Words, Style and Effects, each an icon over its name.
    private var tabRow: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { item in
                let selected = item == tab
                Button { tab = item; if item != .words { editingLine = false } } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.icon).font(.system(size: 19, weight: .semibold))
                        Text(item.rawValue).font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(selected ? Color.white.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.5))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// A voice recording has no picture, so it has no Effects.
    private var tabs: [Tab] { isVoiceTake ? [.words, .style] : Tab.allCases }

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
                Button("Type My Own Captions", systemImage: "character.cursor.ibeam", action: addCaptionHere)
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

    /// The controls of the chosen tool, in a short panel so the video stays big.
    @ViewBuilder private func tabContent(height: CGFloat) -> some View {
        switch tab {
        case .words: wordsPanel(height: height)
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
        case .trim: trimPanel(height: height)
        }
    }

    // MARK: Words

    private var orderedLines: [CaptionSegment] { editing.document.orderedSegments }
    /// The line being edited: the chosen one, else the one at the playhead, else the first.
    private var currentLine: CaptionSegment? {
        orderedLines.first { $0.id == selectedSegmentID } ?? editing.document.segment(at: playback.currentTime) ?? orderedLines.first
    }
    private var currentIndex: Int? { currentLine.flatMap { line in orderedLines.firstIndex { $0.id == line.id } } }

    /// One caption at a time: arrows to the lines before and after, and the words to fix in between.
    private func wordsPanel(height: CGFloat) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                lineArrow("chevron.left", label: "Previous caption", disabled: (currentIndex ?? 0) == 0) { step(-1) }
                TextField("Caption", text: currentTextBinding, axis: .vertical)
                    .lineLimit(1...3)
                    .focused($editingLine)
                    .submitLabel(.done)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(.white.opacity(editingLine ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(editingLine ? 0.5 : 0), lineWidth: 1.5))
                    .accessibilityLabel("Caption text")
                lineArrow("chevron.right", label: "Next caption", disabled: (currentIndex ?? 0) >= orderedLines.count - 1) { step(1) }
            }
            HStack(spacing: 4) {
                if let currentIndex, let line = currentLine {
                    Text("Caption \(currentIndex + 1) of \(orderedLines.count) · \(CaptionTime.format(line.startTime))")
                        .font(.footnote.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                if editingLine {
                    Button("Done") { editingLine = false }.font(.subheadline.weight(.semibold)).frame(minHeight: 40).padding(.horizontal, 8)
                }
                Button(action: addCaptionHere) { Image(systemName: "plus.bubble").frame(width: 40, height: 40).contentShape(Rectangle()) }
                    .accessibilityLabel("Add a caption here")
                Button { editing.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 40).contentShape(Rectangle()) }
                    .disabled(!editing.canUndo).accessibilityLabel("Undo")
                captionOptions
            }
            .buttonStyle(.plain)
        }
        .frame(height: height, alignment: .top)
    }

    private func lineArrow(_ systemImage: String, label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 17, weight: .bold)).frame(width: 44, height: 58)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain).opacity(disabled ? 0.3 : 1).disabled(disabled).accessibilityLabel(label)
    }

    private var currentTextBinding: Binding<String> {
        Binding(get: { currentLine?.text ?? "" }, set: { value in
            guard let line = currentLine else { return }
            // Return finishes editing instead of starting a new line.
            if value.contains("\n") { editingLine = false }
            let text = value.replacingOccurrences(of: "\n", with: " ")
            if text != line.text { editing.updateText(id: line.id, text: text) }
        })
    }

    /// Moves to the caption before or after, and shows it on the video.
    private func step(_ offset: Int) {
        guard let index = currentIndex else { return }
        let target = min(max(0, index + offset), orderedLines.count - 1)
        let line = orderedLines[target]
        playback.pause()
        selectedSegmentID = line.id
        // Just inside the line, so the frame shown belongs to it and not to the end of the one before.
        playback.seek(to: min(line.startTime + 0.05, (line.startTime + line.endTime) / 2))
    }

    /// A new caption at the playhead, for words the voice captions missed, open to type into.
    private func addCaptionHere() {
        playback.pause()
        let time = playback.currentTime
        guard let id = editing.insertCaption(at: time, duration: playback.duration) else {
            errorMessage = "There's a caption here already. Move to a pause between captions to add one, or fix this caption's words."
            return
        }
        selectedSegmentID = id; tab = .words; editingLine = true
        saveTrack(source: session?.captionTrack?.source ?? .speechRecognition)
    }

    /// A caption left empty after typing is taken out again.
    private func removeEmptyCaptions() {
        let empty = editing.document.segments.filter { $0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !empty.isEmpty else { return }
        empty.forEach { editing.delete(id: $0.id) }
        if let selectedSegmentID, empty.contains(where: { $0.id == selectedSegmentID }) { self.selectedSegmentID = nil }
        saveTrack(source: session?.captionTrack?.source ?? .speechRecognition)
    }

    // MARK: Trim

    private var currentCutPlan: VideoCutPlan { cutPlan ?? VideoCutPlan(duration: playback.duration) }

    /// Trim the start and end, and cut parts out of the middle. Nothing changes until Apply.
    private func trimPanel(height: CGFloat) -> some View {
        let plan = currentCutPlan
        return VStack(spacing: 8) {
            CutBar(plan: plan, duration: playback.duration, playhead: playback.currentTime, cutFrom: cutFrom) { playback.pause(); playback.seek(to: $0) }
                .frame(height: 30)
            HStack(spacing: 6) {
                trimButton("Start Here", systemImage: "arrow.right.to.line") { var value = plan; value.start = min(playback.currentTime, value.end - 0.5); cutPlan = value }
                trimButton(cutFrom == nil ? "Cut From Here" : "Cut To Here", systemImage: "scissors", highlighted: cutFrom != nil) { markCut() }
                trimButton("End Here", systemImage: "arrow.left.to.line") { var value = plan; value.end = max(playback.currentTime, value.start + 0.5); cutPlan = value }
            }
            HStack(spacing: 8) {
                Text(cutFrom != nil ? "Move to where the cut ends, then tap Cut To Here." : "Keeps \(CaptionTime.format(plan.keptDuration)) of \(CaptionTime.format(playback.duration))")
                    .font(.footnote.monospacedDigit()).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                Spacer(minLength: 4)
                if cutPlan != nil || cutFrom != nil { Button("Reset") { cutPlan = nil; cutFrom = nil }.font(.subheadline) }
                Button("Apply") { confirmingCut = true }
                    .font(.subheadline.weight(.semibold)).buttonStyle(.borderedProminent)
                    .disabled(plan.keepsEverything(of: playback.duration) || plan.keptRanges.isEmpty || isWorking)
            }
        }
        .buttonStyle(.plain)
        .frame(height: max(height, 120), alignment: .top)
    }

    private func trimButton(_ title: String, systemImage: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button { playback.pause(); action() } label: {
            Label(title, systemImage: systemImage).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(highlighted ? Color.orange.opacity(0.35) : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    /// The first tap marks where a cut starts, the second where it ends.
    private func markCut() {
        let time = playback.currentTime
        guard let from = cutFrom else { cutFrom = time; return }
        cutFrom = nil
        let range = min(from, time)...max(from, time)
        guard range.upperBound - range.lowerBound >= VideoCutPlan.minimumPart else { return }
        var value = currentCutPlan; value.cuts.append(range); cutPlan = value
    }

    /// Makes the trimmed video, moves the captions with it, and puts it in place of the take's video.
    private func applyCut() async {
        guard let session, let url = session.videoURL, let plan = cutPlan else { return }
        isWorking = true; playback.pause()
        do {
            let trimmed = try await VideoCutService.export(url, plan: plan)
            let source = session.captionTrack?.source ?? .speechRecognition
            editing.replaceAll(with: plan.apply(to: editing.document))
            if let heard = session.rawTranscript { session.rawTranscript = plan.apply(to: heard) }
            session.spokenWords = session.spokenWords.compactMap { word in
                guard let start = plan.newTime(for: word.startTime) else { return nil }
                var moved = word; moved.startTime = start; moved.endTime = plan.newTime(for: word.endTime) ?? start; return moved
            }
            session.videoReference = trimmed.path
            session.duration = plan.keptDuration
            saveTrack(source: source)
            // Only the app's own copy of the take is removed, never a file kept anywhere else.
            if url.standardizedFileURL.path.hasPrefix(URL.applicationSupportDirectory.appending(path: "PromptFlowStudio/Media").standardizedFileURL.path) { try? FileManager.default.removeItem(at: url) }
            playback.load(ImportedMedia(url: trimmed, duration: session.duration, hasAudio: true))
            cutPlan = nil; cutFrom = nil
        } catch { errorMessage = error.localizedDescription }
        isWorking = false
    }

    private var captionTapAction: (() -> Void)? {
        guard hasCaptions else { return nil }
        return { editCurrentCaption() }
    }

    /// A tap on the caption on the video: stop there and open its words to edit.
    private func editCurrentCaption() {
        playback.pause()
        // Keeps the line you just moved to; otherwise the one on screen.
        let time = playback.currentTime
        let chosenIsShown = currentLine.map { $0.startTime - 0.25 <= time && time <= $0.endTime + 0.25 } ?? false
        if !chosenIsShown, let line = editing.document.segment(at: time) { selectedSegmentID = line.id }
        tab = .words
        editingLine = true
    }

    private func goBack() {
        editingLine = false
        playback.pause()
        let back = environment.router.previousDestination
        environment.router.destination = back == .captions ? .library : back
    }

    private var captionOptions: some View {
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
        } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 40, height: 40) }
        .accessibilityLabel("Caption options")
    }

    var body: some View {
        styled
        .sheet(isPresented: $showingFineTune) { fineTune }
        .sheet(isPresented: $showingSubtitleExport) { NavigationStack { CaptionExportView(document: editing.document).navigationTitle("Subtitle File").toolbar { Button("Done") { showingSubtitleExport = false } } } }
        .onChange(of: session?.id) { loadSession() }
        .onChange(of: playback.currentTime) { _, time in if !editingLine, let line = editing.document.segment(at: time) { selectedSegmentID = line.id } }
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
        .alert("Trim the video?", isPresented: $confirmingCut) {
            Button("Trim Video", role: .destructive) { workTask?.cancel(); workTask = Task { await applyCut() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The parts you took out are removed from this take, and your captions move with the video. Copies you saved to Photos are kept.") }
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
        effects = session.videoEffects; tab = .words; editingLine = false; cutPlan = nil; cutFrom = nil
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
        // Words heard while recording, the same ones the prompter lit up, time the script to your voice and say where you stopped.
        let made = TakeCaptionMaker.scriptCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents, spoken: session.spokenWords, settings: segmentationSettings)
        editing.replaceAll(with: made.document)
        saveTrack(source: made.aligned ? .alignedPrompterScript : .prompterScript)
    }
    private func autoCaption() { showingAutoCaptionSetup = true }
    private func autoSync() { workTask?.cancel(); workTask = Task { await transcribe(alignToScript: true) } }
    private func transcribe(alignToScript: Bool) async {
        guard let session, let videoURL = session.videoURL else { return }; isWorking = true; errorMessage = nil
        session.transcriptionStatus = .transcribing
        if alignToScript { session.alignmentStatus = .aligning }
        persist()
        do {
            let audioURL = try await MediaImportService().extractAudio(from: videoURL)
            defer { try? FileManager.default.removeItem(at: audioURL) }
            let transcript = try await speech.transcribeAudio(at: audioURL, locale: Locale(identifier: selectedLocaleIdentifier))
            session.rawTranscript = transcript
            if alignToScript {
                let scriptDocument = ScriptCaptionTimingService().makeCaptions(script: session.scriptSnapshot, duration: session.duration, events: session.playbackEvents)
                let recognized = transcript.orderedSegments.flatMap(\.timedWords)
                let alignment = ScriptAlignmentService().align(scriptDocument: scriptDocument, recognizedWords: recognized)
                editing.replaceAll(with: CaptionSegmentationService().segment(document: alignment.document, settings: segmentationSettings, source: .prompterScript)); session.alignmentStatus = alignment.unalignedWordCount == 0 ? .aligned : .needsReview; saveTrack(source: .alignedPrompterScript)
            } else {
                // What was said, word for word; words that are also in the script take its spelling.
                let heard = transcript.orderedSegments.flatMap { $0.timedWords.sorted { $0.order < $1.order } }
                let said = SpeechTranscriptionService.document(from: TakeCaptionMaker.saidWords(heard: heard, script: session.scriptSnapshot))
                editing.replaceAll(with: CaptionSegmentationService().segment(document: said, settings: segmentationSettings, source: .autoCaption)); saveTrack(source: .speechRecognition)
            }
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
        // While a take is open the page has its own Back, so the tab bar steps aside to give the video room.
        .toolbar(playback.url != nil ? .hidden : .visible, for: .tabBar)
        #endif
        .onAppear { if let saved = CaptionPreset.builtIns.first(where: { $0.name == captionStyleName }) { preset = saved }; loadSession() }
        .onChange(of: preset.name) { _, name in captionStyleName = name }
        .onDisappear { playback.pause() }
        .onChange(of: isVoiceTake) { _, voice in if voice && (tab == .effects || tab == .trim) { tab = .words } }
        .onChange(of: editingLine) { _, editing in if !editing { removeEmptyCaptions() } }
        .onChange(of: effects, initial: true) { _, value in playback.setEffects(value) }
    }

    /// The project's name, or Imported Video.
    private func takeName(_ take: RecordingSession) -> String {
        take.scriptID.flatMap { id in scripts.first { $0.id == id } }.map { $0.project?.title ?? $0.title } ?? "Imported Video"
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

/// The whole take as a bar: the parts kept are bright, the parts trimmed or cut are dim, with the playhead on top.
/// Tap or drag along it to move through the take.
private struct CutBar: View {
    let plan: VideoCutPlan
    let duration: TimeInterval
    let playhead: TimeInterval
    let cutFrom: TimeInterval?
    let seek: (TimeInterval) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let x: (TimeInterval) -> CGFloat = { duration > 0 ? CGFloat($0 / duration) * width : 0 }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.12))
                ForEach(Array(plan.keptRanges.enumerated()), id: \.offset) { _, range in
                    RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.85))
                        .frame(width: max(2, x(range.upperBound) - x(range.lowerBound)))
                        .offset(x: x(range.lowerBound))
                }
                if let cutFrom {
                    let low = min(cutFrom, playhead), high = max(cutFrom, playhead)
                    Rectangle().fill(Color.orange.opacity(0.6)).frame(width: max(2, x(high) - x(low))).offset(x: x(low))
                }
                Capsule().fill(.white).frame(width: 3).offset(x: min(max(0, x(playhead) - 1.5), width - 3))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard width > 0 else { return }
                seek(min(max(0, Double(value.location.x / width) * duration), duration))
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Trim timeline")
        .accessibilityValue("Keeps \(CaptionTime.format(plan.keptDuration)) of \(CaptionTime.format(duration))")
    }
}
