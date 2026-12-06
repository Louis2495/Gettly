import SwiftUI
import UIKit

enum Palette {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.69, green: 0.62, blue: 1, alpha: 1)
            : UIColor(red: 0.31, green: 0.24, blue: 0.69, alpha: 1)
    })
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.075, green: 0.071, blue: 0.102, alpha: 1)
            : UIColor(red: 0.978, green: 0.969, blue: 0.953, alpha: 1)
    })
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let line = Color.primary.opacity(0.09)

    static func display(_ style: Font.TextStyle) -> Font {
        .system(style, design: .serif, weight: .semibold)
    }
}

extension TaskColor {
    var tint: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .gray: .gray
        }
    }
}

struct CaptureButton: View {
    @EnvironmentObject private var route: VoiceRoute
    var body: some View {
        Button { route.start() } label: {
            Image(systemName: "mic.fill").font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Start voice capture")
    }
}

struct EmptyMessage: View {
    let title: String
    let detail: String
    let icon: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.title2).foregroundStyle(Palette.accent)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(22)
    }
}

struct StoreError: ViewModifier {
    @EnvironmentObject private var store: BoardStore
    func body(content: Content) -> some View {
        content.alert("Gettly", isPresented: Binding(get: { store.error != nil },
                                                    set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) { store.error = nil }
        } message: {
            Text(store.error ?? "")
        }
    }
}
