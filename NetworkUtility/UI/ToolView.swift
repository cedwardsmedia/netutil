import AppKit
import SwiftUI

/// A tool's tab: its options on top and its output below.
struct ToolView: View {
    let tool: Tool
    @Bindable var model: AppModel

    private var session: ToolSession { model.session(for: tool) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text(tool.summary)
                    .foregroundStyle(.secondary)
                HStack(alignment: .bottom, spacing: 16) {
                    options
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.run(tool) }
                    Spacer(minLength: 0)
                    runButton
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()

            output
        }
    }

    private var runButton: some View {
        Button(session.isRunning ? "Stop" : tool.actionTitle) {
            if session.isRunning { session.stop() } else { model.run(tool) }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    // MARK: - Options

    @ViewBuilder
    private var options: some View {
        switch tool {
        case .netstat:
            Picker("Show:", selection: $model.netstat.report) {
                ForEach(NetstatForm.Report.allCases) { Text($0.title).tag($0) }
            }
            .fixedSize()

        case .ping:
            field("Host", text: $model.ping.host, prompt: "example.com or 192.0.2.1")
            Toggle("Stop after", isOn: $model.ping.isLimited)
            TextField("Number of pings", value: $model.ping.count, format: .number)
                .frame(width: 56)
                .disabled(!model.ping.isLimited)
            Text("pings")

        case .lookup:
            field("Domain or IP address", text: $model.lookup.name, prompt: "example.com")
            labeled("Record type") {
                Picker("Record type", selection: $model.lookup.recordType) {
                    ForEach(LookupForm.recordTypes, id: \.self) { Text($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            field("DNS server (optional)", text: $model.lookup.server, prompt: "System default")

        case .traceroute:
            field("Host", text: $model.traceroute.host, prompt: "example.com or 192.0.2.1")
            Toggle("Look up host names", isOn: $model.traceroute.resolvesNames)

        case .whois:
            field("Domain, IP address, or network", text: $model.whois.query, prompt: "example.com")
            field("Whois server (optional)", text: $model.whois.server, prompt: "Automatic")

        case .finger:
            field("User (optional)", text: $model.finger.user, prompt: "Everyone logged in")
            Text("@")
            field("Host", text: $model.finger.host, prompt: "example.com")

        case .portScan:
            VStack(alignment: .leading, spacing: 10) {
                field("Host or network", text: $model.portScan.host, prompt: "192.0.2.1 or 192.0.2.0/24")
                HStack(spacing: 16) {
                    Toggle("Only ports", isOn: $model.portScan.limitsPorts)
                    TextField("Ports", text: $model.portScan.ports, prompt: Text("22,80,8000-8100"))
                        .frame(width: 130)
                        .disabled(!model.portScan.limitsPorts)
                    Toggle("Identify services", isOn: $model.portScan.detectsServices)
                    Toggle("Scan even if the host seems down", isOn: $model.portScan.skipsPing)
                }
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        labeled(label) {
            TextField(label, text: text, prompt: Text(prompt))
                .labelsHidden()
                .frame(minWidth: 140, maxWidth: 320)
                .autocorrectionDisabled()
        }
    }

    private func labeled(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .accessibilityHidden(true)
            control()
        }
    }

    // MARK: - Output

    private var output: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(session.commandText.isEmpty ? "Output" : session.commandText)
                    .font(.system(size: 12, design: session.commandText.isEmpty ? .default : .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
                status
                Button("Copy", systemImage: "doc.on.doc", action: copyOutput)
                    .help("Copy output")
                    .disabled(session.log.isEmpty)
                Button("Clear", systemImage: "trash", action: session.clear)
                    .help("Clear output")
                    .disabled(session.log.isEmpty)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .frame(height: 40)
            Divider()
            ConsoleView(log: session.log)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card()
    }

    @ViewBuilder
    private var status: some View {
        switch session.status {
        case .idle:
            EmptyView()
        case .running:
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("Running")
        case .finished:
            Text("Done")
        case .stopped:
            Text("Stopped")
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.orange)
                .lineLimit(1)
                .help(message)
                .layoutPriority(1)
        }
    }

    private func copyOutput() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.log.text, forType: .string)
    }
}

private extension Tool {
    var actionTitle: String {
        switch self {
        case .netstat: "Show"
        case .ping: "Ping"
        case .lookup, .whois: "Look Up"
        case .traceroute: "Trace"
        case .finger: "Finger"
        case .portScan: "Scan"
        }
    }
}
