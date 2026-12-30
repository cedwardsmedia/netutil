import AppKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            TabBar(selection: $model.tab)
                .frame(maxWidth: .infinity)
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(32)
        .frame(minWidth: 860, minHeight: 480)
        .background(WindowBackground().ignoresSafeArea())
        .overlay(alignment: .top) { TitleBarTint() }
        .modifier(WindowToolbar(refresh: model.refresh))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.terminateAll()
        }
    }

    @ViewBuilder
    private var page: some View {
        switch model.tab {
        case .info:
            InfoView(model: model)
        case .tool(let tool):
            ToolView(tool: tool, model: model)
                // Gives each tool its own output view and scroll position.
                .id(tool)
        }
    }
}

/// The row of tabs, with the selected one filled in.
private struct TabBar: View {
    @Binding var selection: AppTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.all) { tab in
                let isSelected = tab == selection
                Button { selection = tab } label: {
                    Text(tab.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.75))
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(isSelected ? Color.accentColor : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .glassCapsule()
        .fixedSize()
    }
}

/// Lightens the title bar and draws the line under it, as in the design.
private struct TitleBarTint: View {
    var body: some View {
        GeometryReader { proxy in
            let height = proxy.safeAreaInsets.top
            Color.white.opacity(0.12)
                .frame(height: height)
                .overlay(alignment: .bottom) { Color.white.opacity(0.35).frame(height: 1) }
                .offset(y: -height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A centered title and a refresh button.
private struct WindowToolbar: ViewModifier {
    let refresh: @MainActor () -> Void

    func body(content: Content) -> some View {
        styled(content).toolbarBackground(.hidden, for: .windowToolbar)
    }

    @ViewBuilder
    private func styled(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.toolbar {
                // macOS 26 puts toolbar items on glass, which a title shouldn't have.
                ToolbarItem(placement: .principal) { title }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .primaryAction) { button }
            }
        } else {
            plain(content)
        }
        #else
        plain(content)
        #endif
    }

    private func plain(_ content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .principal) { title }
            ToolbarItem(placement: .primaryAction) { button }
        }
    }

    private var title: some View {
        Text("Network Utility").font(.system(size: 15, weight: .medium))
    }

    private var button: some View {
        Button(action: refresh) {
            Label("Refresh", systemImage: "arrow.clockwise")
        }
        .help("Refresh")
    }
}
