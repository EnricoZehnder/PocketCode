import SwiftUI
import UIKit

/// App chrome colours. The editor surface uses the editor theme; these cover lists, cards and bars.
enum PC {
    static func background(_ s: AppSettings, _ scheme: ColorScheme) -> Color {
        if scheme == .dark { return s.oledBlack ? .black : Color(hex: 0x0B0D12) }
        return Color(uiColor: .systemGroupedBackground)
    }

    static func surface(_ s: AppSettings, _ scheme: ColorScheme) -> Color {
        if scheme == .dark { return s.oledBlack ? Color(hex: 0x0C0D10) : Color(hex: 0x14171F) }
        return Color(uiColor: .secondarySystemGroupedBackground)
    }

    static func border(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)
    }

    static let mono = Font.system(.body, design: .monospaced)
    static let monoSmall = Font.system(.caption, design: .monospaced)
}

struct CardModifier: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(PC.surface(app.settings, scheme), in: RoundedRectangle(cornerRadius: app.settings.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: app.settings.cornerRadius, style: .continuous).strokeBorder(PC.border(scheme)))
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }
}

struct ScreenBackground: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.background(PC.background(app.settings, scheme).ignoresSafeArea())
    }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }
}

struct IconBadge: View {
    var symbol: String
    var tint: Color
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct SectionHeader: View {
    var title: String
    var trailing: AnyView? = nil
    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            Spacer()
            trailing
        }
        .padding(.horizontal, 4)
    }
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent)
            }
        }
    }
}

struct ToastView: View {
    var message: String
    var body: some View {
        Text(message)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }
}

/// Wraps UIActivityViewController for sharing files (exports, screenshots, backups).
struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ShareItem: Identifiable {
    let id = UUID()
    var items: [Any]
}

enum Haptics {
    @MainActor static func tap(_ enabled: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    @MainActor static func success(_ enabled: Bool) {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

extension Int64 {
    var byteString: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

/// A text field alert used for naming files, folders and projects.
struct NamePrompt: Identifiable {
    let id = UUID()
    var title: String
    var message: String? = nil
    var initial: String = ""
    var confirm: String = "Create"
    var action: (String) -> Void
}

struct NamePromptModifier: ViewModifier {
    @Binding var prompt: NamePrompt?
    @State private var text = ""

    func body(content: Content) -> some View {
        content.alert(prompt?.title ?? "", isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
            TextField("Name", text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Cancel", role: .cancel) { prompt = nil }
            Button(prompt?.confirm ?? "OK") {
                let value = text
                let action = prompt?.action
                prompt = nil
                action?(value)
            }
        } message: {
            if let m = prompt?.message { Text(m) }
        }
        .onChange(of: prompt?.id) { _, _ in text = prompt?.initial ?? "" }
    }
}

extension View {
    func namePrompt(_ prompt: Binding<NamePrompt?>) -> some View { modifier(NamePromptModifier(prompt: prompt)) }
}
