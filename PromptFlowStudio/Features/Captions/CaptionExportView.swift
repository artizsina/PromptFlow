import SwiftUI
import UniformTypeIdentifiers

struct CaptionExportView: View {
    let document: CaptionDocument
    @State private var exportDocument: CaptionTextFile?
    @State private var filename = "Captions"
    @State private var isExporting = false
    @State private var errorMessage: String?
    private let exporter = CaptionExporter()

    var body: some View {
        Form {
            Section("Subtitle Files") {
                LabeledContent("Validation") { StudioStatusBadge(title: validationTitle, color: exporter.validate(document) == nil ? StudioTheme.success : StudioTheme.warning) }
                Button { prepareExport(format: .srt) } label: { Label("Export SRT", systemImage: "doc.badge.arrow.up") }.disabled(exporter.validate(document) != nil)
                Button { prepareExport(format: .webVTT) } label: { Label("Export WebVTT", systemImage: "doc.badge.arrow.up") }.disabled(exporter.validate(document) != nil)
            }
            Section("Video") { LabeledContent("Burned-in captions") { StudioStatusBadge(title: "Future Capability") }; Text("Video rendering is intentionally unavailable until the recording pipeline is implemented.").font(.callout).foregroundStyle(.secondary) }
            if let errorMessage { Section { Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(StudioTheme.warning) } }
        }.formStyle(.grouped).fileExporter(isPresented: $isExporting, document: exportDocument, contentType: .plainText, defaultFilename: filename) { result in if case let .failure(error) = result { errorMessage = error.localizedDescription } }
    }

    private var validationTitle: String { exporter.validate(document)?.localizedDescription ?? "Ready" }
    private func prepareExport(format: CaptionExportFormat) { do { let text = try format == .srt ? exporter.srt(document) : exporter.webVTT(document); exportDocument = CaptionTextFile(text: text); filename = format == .srt ? "Captions.srt" : "Captions.vtt"; errorMessage = nil; isExporting = true } catch { errorMessage = error.localizedDescription } }
}

private enum CaptionExportFormat { case srt, webVTT }
private struct CaptionTextFile: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { text = configuration.file.regularFileContents.flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}
