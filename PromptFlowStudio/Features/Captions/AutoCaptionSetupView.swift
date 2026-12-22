import SwiftUI

struct AutoCaptionSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var languageIdentifier: String
    @State private var settings: CaptionSegmentationSettings
    let locales: [Locale]
    let needsServer: (String) -> Bool
    let start: (CaptionSegmentationSettings) -> Void

    init(languageIdentifier: Binding<String>, settings: CaptionSegmentationSettings, locales: [Locale], needsServer: @escaping (String) -> Bool = { _ in false }, start: @escaping (CaptionSegmentationSettings) -> Void) { _languageIdentifier = languageIdentifier; _settings = State(initialValue: settings); self.locales = locales; self.needsServer = needsServer; self.start = start }
    var body: some View {
        NavigationStack {
            Form {
                Section("Recognition") { Picker("Language", selection: $languageIdentifier) { ForEach(locales, id: \.identifier) { Text($0.localizedString(forIdentifier: $0.identifier) ?? $0.identifier).tag($0.identifier) } }; Toggle("Preserve exact spoken words", isOn: $settings.preserveExactSpokenWords); Toggle("Remove filler words", isOn: $settings.removeFillerWords).disabled(settings.preserveExactSpokenWords); Toggle("Punctuation", isOn: $settings.preservePunctuation) }
                Section { Label(needsServer(languageIdentifier) ? "This language is recognized by Apple's speech service, so the take's audio is sent to Apple to make captions." : "Captions are made on this device. Your audio is not sent anywhere.", systemImage: needsServer(languageIdentifier) ? "network" : "lock.iphone").font(.callout).foregroundStyle(.secondary) } header: { Text("Privacy") }
                Section("Segmentation") { Picker("Preset", selection: $settings.preset) { ForEach(CaptionSegmentationPreset.allCases) { Text($0.rawValue).tag($0) } }.onChange(of: settings.preset) { _, preset in let preserved = settings; settings = .settings(for: preset); settings.preserveExactSpokenWords = preserved.preserveExactSpokenWords; settings.removeFillerWords = preserved.removeFillerWords }; Stepper("Maximum words: \(settings.maxWords)", value: $settings.maxWords, in: 2...12); Stepper("Maximum characters: \(settings.maxCharacters)", value: $settings.maxCharacters, in: 12...80); Picker("Lines", selection: $settings.maxLines) { Text("One line").tag(1); Text("Two lines").tag(2) }; LabeledContent("Silence gap") { Slider(value: $settings.silenceThreshold, in: 0.2...1.5); Text(settings.silenceThreshold, format: .number.precision(.fractionLength(1))) }; LabeledContent("Maximum duration") { Slider(value: $settings.maxDuration, in: 1...7); Text(settings.maxDuration, format: .number.precision(.fractionLength(1))) } }
            }.navigationTitle("Auto Caption").toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }; ToolbarItem(placement: .confirmationAction) { Button("Analyze Video") { start(settings); dismiss() }.keyboardShortcut(.defaultAction) } }
        }.frame(idealWidth: 520, idealHeight: 600)
    }
}
