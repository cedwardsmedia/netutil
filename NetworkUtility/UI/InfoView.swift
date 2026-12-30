import SwiftUI

struct InfoView: View {
    @Bindable var model: AppModel

    private static let columnSpacing: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Select a network interface for information.")
                    .font(.system(size: 14))
                // Two equal halves with the same gap as the cards, so the picker
                // lines up with the card below it.
                HStack(spacing: Self.columnSpacing) {
                    InterfacePicker(interfaces: model.interfaces, selection: $model.selectedInterfaceID)
                        .frame(maxWidth: .infinity)
                    HStack {
                        Spacer()
                        if let interface = model.selectedInterface {
                            LinkBadge(isActive: interface.isActive)
                        }
                    }
                }
            }
            if let interface = model.selectedInterface {
                ScrollView {
                    details(interface)
                        // Leaves room for the shadows, which the scroll view would cut off.
                        .padding(.bottom, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .task {
            while !Task.isCancelled {
                await model.refreshInterfaces()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func details(_ interface: NetworkInterface) -> some View {
        HStack(alignment: .top, spacing: Self.columnSpacing) {
            InfoCard(title: "Interface Information", symbol: "arrow.left.and.right", detail: interface.id) {
                InfoRow("Hardware Address", interface.hardwareAddress, isCode: true)
                InfoRow(interface.addresses.count > 1 ? "IP Addresses" : "IP Address",
                        interface.addresses.isEmpty ? nil : interface.addresses.joined(separator: "\n"), isCode: true)
                InfoRow("Link Speed", interface.linkSpeedText, isCode: true)
                InfoRow("Link Status", interface.isActive ? "Active" : "Inactive")
                InfoRow("Vendor", interface.vendor)
                InfoRow("Model", interface.model, isCode: true)
            }
            InfoCard(title: "Transfer Statistics", symbol: "arrow.up.arrow.down", detail: "Packets") {
                InfoRow("Sent Packets", interface.counters.sentPackets.formatted(), isCode: true)
                InfoRow("Send Errors", interface.counters.sendErrors.formatted(), isCode: true)
                InfoRow("Recv Packets", interface.counters.receivedPackets.formatted(), isCode: true)
                InfoRow("Recv Errors", interface.counters.receiveErrors.formatted(), isCode: true)
                InfoRow("Collisions", interface.counters.collisions.formatted(), isCode: true)
            }
        }
        // Makes both cards as tall as the taller one.
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct InterfacePicker: View {
    let interfaces: [NetworkInterface]
    @Binding var selection: String?

    private var title: String {
        interfaces.first { $0.id == selection }?.menuTitle ?? "No interfaces found"
    }

    var body: some View {
        Menu {
            Picker("Network interface", selection: $selection) {
                ForEach(interfaces) { interface in
                    Text(interface.menuTitle).tag(Optional(interface.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: 14))
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6))
            }
            .padding(.leading, 16)
            .padding(.trailing, 5)
            .frame(height: 38)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("Network interface")
        .accessibilityValue(title)
    }
}

private struct LinkBadge: View {
    let isActive: Bool

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isActive ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)
            Text(isActive ? "Active Link" : "Inactive Link")
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 16)
        .frame(height: 26)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

private struct InfoCard<Rows: View>: View {
    let title: String
    let symbol: String
    let detail: String
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                Spacer()
                Text(detail)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 11) { rows }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }
}

private struct InfoRow: View {
    let label: String
    let value: String?
    let isCode: Bool

    init(_ label: String, _ value: String?, isCode: Bool = false) {
        self.label = label
        self.value = value
        self.isCode = isCode
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label + ":")
                .foregroundStyle(.secondary)
                .frame(width: 130, alignment: .trailing)
            Text(value ?? "—")
                .font(.system(size: 13, design: isCode ? .monospaced : .default))
                .textSelection(.enabled)
        }
        .font(.system(size: 13))
        .accessibilityElement(children: .combine)
    }
}
