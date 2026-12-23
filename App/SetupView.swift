import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var pairer: Pairer
    @ObservedObject private var updates = Updates.shared
    @AppStorage("ownVPN") private var ownVPN = true
    @AppStorage("autoReconnect") private var autoReconnect = false
    @State private var importing = false
    @State private var importError: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let version = updates.available {
                    Section {
                        Link(destination: Updates.page) {
                            Label(L("Version \(version) is available. Tap to download"), systemImage: "arrow.down.circle.fill")
                                .font(.headline)
                        }
                    }
                }
                Section {
                    step(done: pairer.paired, busy: pairer.running, title: L("Pairing"),
                         detail: pairer.paired ? L("This iPhone trusts Lochanger") : L("You only do this once"))
                    if pairer.running {
                        guide
                        Button(L("Cancel pairing"), role: .destructive) { pairer.cancel() }
                    } else {
                        Button(pairer.paired ? L("Pair again") : L("Pair on this iPhone")) {
                            engine.disconnect()
                            pairer.start()
                        }
                        Button(L("Import a pairing file")) { importing = true }
                    }
                    if let importError = importError { Text(importError).font(.footnote).foregroundStyle(.red) }
                }
                Section {
                    step(done: engine.phase == .connected, busy: engine.phase == .connecting, title: L("Connection"),
                         detail: engine.detail)
                    if engine.phase == .off {
                        Button(L("Connect")) { engine.connect() }.disabled(!pairer.paired)
                    } else {
                        Button(L("Disconnect"), role: .destructive) { engine.disconnect() }
                    }
                } footer: {
                    if engine.blocked { Text(L("Turn Airplane Mode on for a few seconds, then off. Lochanger reconnects by itself.")) }
                }
                Section {
                    Toggle(L("Reconnect automatically"), isOn: $autoReconnect)
                    Button(L("Test the shortcut")) {
                        dismiss()
                        Reconnect.shared.run()
                    }
                } header: {
                    Text(L("Reconnect shortcut"))
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("In the Shortcuts app, create a shortcut with this exact name:"))
                        Text(Reconnect.shortcut).font(.footnote.weight(.semibold)).textSelection(.enabled)
                        Text(L("Add: Set Cellular Data off, Wait 3 seconds, Set Cellular Data on. Use Airplane Mode instead if that works better for you."))
                        Text(L("Automatic runs switch to Shortcuts and back, only while Lochanger is on screen."))
                    }
                }
                Section {
                    Toggle(L("Use Lochanger's built-in VPN"), isOn: $ownVPN)
                    NavigationLink(L("Connection log")) { LogView() }
                } footer: {
                    Text(L("Turn this off if you want to use LocalDevVPN."))
                }
                Section {
                    Link(destination: URL(string: "https://github.com/bolaconnect/Emulater-GPS")!) {
                        LabeledContent("Lochanger \(Updates.current)", value: "bolaconnect")
                    }
                }
            }
            .navigationTitle(L("Connection"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                do {
                    try Files.importPairing(from: result.get())
                    importError = nil
                    pairer.refresh()
                } catch {
                    importError = error.localizedDescription
                }
            }
        }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("1. Keep Wi-Fi on and open the Settings app."))
            Text(L("2. Go to Privacy & Security, then Developer Mode."))
            Text(L("3. Choose to pair with Lochanger, then come back here."))
            if let pin = pairer.pin { Text(L("If asked for a code: \(pin)")).font(.headline.monospacedDigit()) }
        }
        .font(.subheadline)
    }

    private func step(done: Bool, busy: Bool, title: String, detail: String) -> some View {
        HStack(spacing: 14) {
            Group {
                if busy {
                    ProgressView()
                } else {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(done ? Theme.real : Color.secondary)
                }
            }
            .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct LogView: View {
    @ObservedObject private var log = AppLog.shared

    var body: some View {
        List {
            ForEach(Array(log.lines.enumerated().reversed()), id: \.offset) { line in
                Text(line.element).font(.footnote.monospacedDigit()).textSelection(.enabled)
            }
        }
        .overlay {
            if log.lines.isEmpty { Text(L("Nothing yet. Connect to start logging.")).foregroundStyle(.secondary) }
        }
        .navigationTitle(L("Log"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ShareLink(item: log.text) { Label(L("Share log"), systemImage: "square.and.arrow.up") }
                Button { log.clear() } label: { Label(L("Clear log"), systemImage: "trash") }
            }
        }
    }
}
