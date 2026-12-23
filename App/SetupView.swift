import SwiftUI
import UniformTypeIdentifiers

struct SetupView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var pairer: Pairer
    var embedded = false
    /// Closes the whole sheet. Defaults to dismissing this screen.
    var close: (() -> Void)?
    @AppStorage("ownVPN") private var ownVPN = true
    @State private var importing = false
    @State private var importError: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetShell(embedded: embedded) {
            List {
                Section {
                    step(done: pairer.paired, busy: pairer.running, title: L("Pairing"),
                         detail: pairer.paired ? L("This iPhone trusts Lochanger") : L("You only do this once"))
                    if pairer.running {
                        guide
                        Button(action: SystemLink.settings) {
                            Label(L("Open the Settings app"), systemImage: "gear")
                        }
                        Text(L("If Settings opens on another page, go back to the main list and search for Developer Mode."))
                            .font(.footnote).foregroundStyle(.secondary)
                        Button(L("Cancel pairing"), role: .destructive) { pairer.cancel() }
                    } else {
                        if Pairer.onDevice {
                            Button(pairer.paired ? L("Pair again") : L("Pair on this iPhone")) {
                                engine.disconnect()
                                pairer.start()
                            }
                        } else {
                            Text(L("Pairing on the device needs iOS 27. On this version, make an RPPairing file with iLoader on a computer, send it to this iPhone and import it."))
                                .font(.subheadline)
                            Link(destination: Pairer.computerTool) {
                                Label(L("Get iLoader for your computer"), systemImage: "desktopcomputer")
                            }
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
                    Button(action: SystemLink.reconnectShortcut) {
                        Label(L("Get the shortcut"), systemImage: "square.and.arrow.down")
                    }
                    Button {
                        if let close = close { close() } else { dismiss() }
                        Reconnect.shared.run()
                    } label: { Label(L("Test the shortcut"), systemImage: "play.fill") }
                    NavigationLink { AutomationGuide() } label: {
                        Label(L("How it works"), systemImage: "bolt.badge.automatic.fill")
                    }
                } header: {
                    Text(L("Automatic reconnect"))
                } footer: {
                    Text(L("Runs each time you open Lochanger. Keep the name \(Reconnect.shortcut) so the Reconnect button can find it too."))
                }
                Section {
                    Toggle(L("Use Lochanger's built-in VPN"), isOn: $ownVPN)
                    NavigationLink(L("Connection log")) { LogView() }
                } footer: {
                    Text(L("Turn this off if you want to use LocalDevVPN."))
                }
            }
            .navigationTitle(L("Connection"))
            .navigationBarTitleDisplayMode(.inline)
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
