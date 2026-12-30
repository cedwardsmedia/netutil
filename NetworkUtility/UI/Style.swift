import AppKit
import SwiftUI

extension View {
    /// Real glass on macOS 26 and later, and a frosted material before that.
    @ViewBuilder
    func glassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            frostedCapsule()
        }
        #else
        frostedCapsule()
        #endif
    }

    private func frostedCapsule() -> some View {
        background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.4)))
    }

    func card() -> some View {
        background(Color(nsColor: .controlBackgroundColor).opacity(0.8), in: RoundedRectangle(cornerRadius: 20))
            .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
    }
}

/// Blurs what's behind the window and adds a light blue tint.
struct WindowBackground: View {
    var body: some View {
        ZStack {
            BehindWindowBlur()
            LinearGradient(colors: [.blue.opacity(0.08), .cyan.opacity(0.10), .indigo.opacity(0.05)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
