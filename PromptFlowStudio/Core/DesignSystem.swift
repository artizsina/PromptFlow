import SwiftUI

enum StudioTheme {
    static let canvas = Color("StudioCanvas")
    static let panel = Color("StudioPanel")
    static let elevated = Color("StudioElevated")
    static let separator = Color("StudioSeparator")
    static let selection = Color("StudioSelection")
    static let warning = Color.orange
    static let success = Color.green
    static let radius: CGFloat = 14
    static let compactRadius: CGFloat = 9
    static let contentWidth: CGFloat = 1080
    static let sidebarWidth: CGFloat = 248
    static let shadow = Color.black.opacity(0.18)
}

enum StudioType {
    static let pageTitle = Font.system(.largeTitle, design: .rounded, weight: .bold)
    static let sectionTitle = Font.system(.title3, design: .rounded, weight: .semibold)
    static let cardTitle = Font.system(.headline, design: .rounded, weight: .semibold)
    static let metadata = Font.system(.caption, design: .rounded, weight: .medium)
}

struct StudioPanel<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        content.padding(18)
            .background(StudioTheme.panel, in: RoundedRectangle(cornerRadius: StudioTheme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: StudioTheme.radius, style: .continuous).stroke(StudioTheme.separator, lineWidth: contrast == .increased ? 1.5 : 0.5))
            .shadow(color: StudioTheme.shadow, radius: 12, y: 5)
    }
}

struct StudioPrimaryButton: View {
    let title: String; let systemImage: String; let action: () -> Void
    var body: some View { Button(action: action) { Label(title, systemImage: systemImage).font(.headline).frame(minHeight: 44).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.large) }
}

struct StudioIconButton: View {
    let systemImage: String; let label: String; let action: () -> Void
    var body: some View { Button(action: action) { Image(systemName: systemImage).frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel(label) }
}

struct StudioEmptyState: View {
    let title: String; let message: String; let systemImage: String
    var actionTitle: String? = nil; var action: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: systemImage).font(.system(size: 38, weight: .light)).foregroundStyle(.secondary).frame(width: 72, height: 72).background(StudioTheme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            VStack(spacing: 7) { Text(title).font(StudioType.sectionTitle); Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360) }
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.borderedProminent).controlSize(.large) }
        }.padding(40).accessibilityElement(children: .contain)
    }
}

struct StudioStatusBadge: View {
    let title: String; var color: Color = .secondary
    var body: some View { Text(title).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4).background(color.opacity(0.15), in: Capsule()).foregroundStyle(color) }
}

struct StudioSearchField: View {
    @Binding var text: String
    var body: some View { TextField("Search", text: $text).textFieldStyle(.roundedBorder).accessibilityLabel("Search projects") }
}

struct StudioInspectorSection<Content: View>: View {
    let title: String; @ViewBuilder var content: Content
    var body: some View { VStack(alignment: .leading, spacing: 12) { Text(title).font(.headline); content }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8) }
}
