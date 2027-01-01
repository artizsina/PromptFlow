import CoreImage
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Where a chosen background photo or video is kept, and how the choice is written into settings.
enum GreenScreenBackgroundStore {
    static var folder: URL {
        let url = URL.applicationSupportDirectory.appendingPathComponent("GreenScreenBackgrounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    /// "" is green; otherwise "image:<file>" or "video:<file>" in `folder`.
    static func decode(_ value: String) -> GreenScreenBackground {
        let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return .green }
        let url = folder.appendingPathComponent(parts[1])
        guard FileManager.default.fileExists(atPath: url.path) else { return .green }
        return parts[0] == "video" ? .video(url) : .image(url)
    }
    static func encode(_ background: GreenScreenBackground) -> String {
        switch background {
        case .green: ""
        case .image(let url): "image:" + url.lastPathComponent
        case .video(let url): "video:" + url.lastPathComponent
        }
    }
    /// Saves a picked photo into the backgrounds folder, shrunk to video size so it is quick to save and to draw. Nil if it can't be read.
    @MainActor static func savePhoto(_ item: PhotosPickerItem, progress: @escaping @MainActor (Double) -> Void = { _ in }) async -> GreenScreenBackground? {
        guard let data = await PickedItemLoader.load(item, as: Data.self, progress: progress) else { return nil }
        let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        let saved = await Task.detached(priority: .userInitiated) { shrinkPhoto(data, to: url) }.value
        return saved ? .image(url) : nil
    }

    /// Writes the photo as a JPEG no bigger than 2560 pixels on its long side, turned upright.
    nonisolated static func shrinkPhoto(_ data: Data, to url: URL, maxPixels: Int = 2560) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }

    /// Copies a picked video into the backgrounds folder. Nil if it can't be read.
    @MainActor static func saveVideo(_ item: PhotosPickerItem, progress: @escaping @MainActor (Double) -> Void = { _ in }) async -> GreenScreenBackground? {
        guard let movie = await PickedItemLoader.load(item, as: BackgroundMovie.self, progress: progress) else { return nil }
        return .video(movie.url)
    }

    /// Removes every saved background except `keep`, so old picks don't pile up.
    static func clean(keeping keep: GreenScreenBackground) {
        let kept: URL? = switch keep { case .green: nil; case .image(let url), .video(let url): url }
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where file.lastPathComponent != kept?.lastPathComponent {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

/// A picked background video, copied straight into the backgrounds folder.
private struct BackgroundMovie: Transferable, Sendable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in SentTransferredFile(movie.url) } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = GreenScreenBackgroundStore.folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return BackgroundMovie(url: copy)
        }
    }
}

/// Loads a picked photo or video and reports how far along it is, since one kept in iCloud is downloaded first.
enum PickedItemLoader {
    @MainActor static func load<T: Transferable & Sendable>(_ item: PhotosPickerItem, as type: T.Type, progress: @escaping @MainActor (Double) -> Void) async -> T? {
        await withCheckedContinuation { continuation in
            let loading = item.loadTransferable(type: type) { result in continuation.resume(returning: try? result.get()) }
            Task { @MainActor in
                while !loading.isFinished && !loading.isCancelled {
                    progress(loading.fractionCompleted)
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    }
}

/// The color looks, the green screen switch, and, with green screen on, what goes behind you and how big each part is.
struct VideoEffectsPicker: View {
    @Binding var effects: VideoEffects
    /// Where the take is paused, for starting a background at that moment.
    var currentTime: Double = 0
    var seek: (Double) -> Void = { _ in }
    @State private var photoItem: PhotosPickerItem?
    @State private var videoItem: PhotosPickerItem?
    @State private var loading = false
    @State private var loadProgress = 0.0
    @State private var failed = false


    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(VideoLook.allCases) { option in
                        chip(option.title, selected: option == effects.look) { effects.look = option }
                    }
                }
            }
            Toggle(isOn: $effects.greenScreen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Green Screen")
                    Text("Keeps only you and the captions, over solid green to drop into a video editor, or over your own photo or video.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if effects.greenScreen { greenScreenControls }
        }
        .onChange(of: photoItem) { _, item in if let item { Task { await loadPhoto(item) } } }
        .onChange(of: videoItem) { _, item in if let item { Task { await loadVideo(item) } } }
    }

    @ViewBuilder private var greenScreenControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Behind you").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                PhotosPicker(selection: $photoItem, matching: .images, preferredItemEncoding: .current) { ChipLabel(title: "Add Photo", systemImage: "photo", selected: false) }.buttonStyle(.plain)
                PhotosPicker(selection: $videoItem, matching: .videos, preferredItemEncoding: .current) { ChipLabel(title: "Add Video", systemImage: "film", selected: false) }.buttonStyle(.plain)
                if loading { LoadingLabel(progress: loadProgress) }
            }
            if effects.clips.isEmpty {
                Text("Solid green for now, ready to key out in a video editor. Add photos and videos to show them behind you instead.").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(effects.clips.enumerated()), id: \.element.id) { index, clip in clipRow(clip, number: index + 1) }
                Text("Each one shows until the next one starts. Pause the take where you want one to begin, then tap Start Here.").font(.caption).foregroundStyle(.secondary)
            }
            if failed { Text("That photo or video couldn't be opened. Try another one.").font(.caption).foregroundStyle(StudioTheme.warning) }
            slider("Your size", value: $effects.personScale, in: 0.3...1.5)
            slider("Left or right", value: $effects.personOffsetX, in: -0.5...0.5)
            slider("Down or up", value: $effects.personOffsetY, in: -0.5...0.5)
            if !effects.clips.isEmpty { slider("Background size", value: $effects.backgroundScale, in: 1...3) }
            Button("Reset Sizes") {
                effects.personScale = 1; effects.personOffsetX = 0; effects.personOffsetY = 0; effects.backgroundScale = 1
            }.font(.callout)
        }
        .padding(12)
        .background(StudioTheme.panel, in: RoundedRectangle(cornerRadius: 12))
    }

    private func slider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        // In a narrow column, such as split screen, the name goes above its slider.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                Text(title).font(.callout).lineLimit(1).frame(width: 132, alignment: .leading)
                Slider(value: value, in: range).frame(minWidth: 140).accessibilityLabel(title)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout).lineLimit(1)
                Slider(value: value, in: range).accessibilityLabel(title)
            }
        }
    }

    private func chip(_ title: String, systemImage: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { ChipLabel(title: title, systemImage: systemImage, selected: selected) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func clipRow(_ clip: BackgroundClip, number: Int) -> some View {
        let isVideo = if case .video = clip.background { true } else { false }
        return HStack(spacing: 10) {
            Image(systemName: isVideo ? "film" : "photo").frame(width: 24).foregroundStyle(.secondary)
            Text("\(isVideo ? "Video" : "Photo") \(number)").font(.callout)
            Button("from \(CaptionTime.format(clip.start))") { seek(clip.start) }.font(.callout.monospacedDigit()).buttonStyle(.borderless)
                .accessibilityLabel("Starts at \(CaptionTime.format(clip.start)). Jump there.")
            Spacer()
            Button("Start Here") { setStart(of: clip.id, to: currentTime) }.font(.callout).buttonStyle(.bordered)
            Button(role: .destructive) { effects.clips.removeAll { $0.id == clip.id } } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless).accessibilityLabel("Remove \(isVideo ? "video" : "photo") \(number)")
        }
    }

    private func setStart(of id: UUID, to time: Double) {
        guard let index = effects.clips.firstIndex(where: { $0.id == id }) else { return }
        effects.clips[index].start = max(0, time)
        effects.clips.sort { $0.start < $1.start }
    }

    /// The first background starts at the beginning; later ones where the take is paused.
    private func setBackground(_ background: GreenScreenBackground) {
        let start = effects.clips.isEmpty ? 0 : currentTime
        effects.clips.append(BackgroundClip(background: background, start: start))
        effects.clips.sort { $0.start < $1.start }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        loading = true; loadProgress = 0; failed = false
        defer { loading = false; photoItem = nil }
        if let background = await GreenScreenBackgroundStore.savePhoto(item, progress: { loadProgress = $0 }) { setBackground(background) } else { failed = true }
    }

    private func loadVideo(_ item: PhotosPickerItem) async {
        loading = true; loadProgress = 0; failed = false
        defer { loading = false; videoItem = nil }
        if let background = await GreenScreenBackgroundStore.saveVideo(item, progress: { loadProgress = $0 }) { setBackground(background) } else { failed = true }
    }
}

/// A spinner, with how much is done once a download from iCloud is under way.
struct LoadingLabel: View {
    let progress: Double
    var body: some View {
        HStack(spacing: 6) {
            ProgressView()
            if progress > 0.02 && progress < 1 { Text(progress, format: .percent.precision(.fractionLength(0))).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .accessibilityValue(progress > 0.02 ? Text(progress, format: .percent.precision(.fractionLength(0))) : Text(""))
    }
}

struct ChipLabel: View {
    let title: String
    let systemImage: String?
    let selected: Bool
    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).foregroundStyle(systemImage == "square.fill" ? Color(red: 0, green: 177 / 255, blue: 64 / 255) : (selected ? Color.white : Color.primary))
            }
            Text(title)
        }
        .font(.subheadline.weight(selected ? .semibold : .regular))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(selected ? Color.accentColor : Color.primary.opacity(0.07), in: Capsule())
        .foregroundStyle(selected ? Color.white : Color.primary)
    }
}
