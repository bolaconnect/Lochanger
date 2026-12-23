import Combine
import CoreLocation
import Network
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// iOS has no way to ask whether Local Network is allowed. This publishes a service and looks for it:
/// finding it proves that access is on. Use from the main thread.
final class NetworkProbe: ObservableObject {
    @Published private(set) var granted = false
    /// True when enough time passed to assume that access is off.
    @Published private(set) var failed = false
    private var browser: NWBrowser?
    private var service: NetService?
    private var run = 0

    func start() {
        guard !granted else { return }
        stop()
        failed = false
        run += 1
        let current = run
        let name = UUID().uuidString
        let service = NetService(domain: "local.", type: "_lochanger._tcp.", name: name, port: 49900)
        service.publish()
        self.service = service
        let browser = NWBrowser(for: .bonjour(type: "_lochanger._tcp", domain: "local."), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.contains {
                if case .service(let other, _, _, _) = $0.endpoint { return other == name }
                return false
            }
            guard found, let self = self else { return }
            self.granted = true
            self.failed = false
            self.stop()
        }
        browser.start(queue: .main)
        self.browser = browser
        // Long enough to read and answer the system prompt.
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self = self, self.run == current, !self.granted else { return }
            self.failed = true
        }
    }

    func stop() {
        browser?.cancel()
        browser = nil
        service?.stop()
        service = nil
    }
}

/// First-time setup. Notices by itself which steps are done and shows one action at a time.
struct WelcomeView: View {
    var embedded = false
    let finish: () -> Void
    @ObservedObject private var engine = Engine.shared
    @ObservedObject private var pairer = Pairer.shared
    @ObservedObject private var verifier = Verifier.shared
    @ObservedObject private var language = Language.shared
    @StateObject private var probe = NetworkProbe()
    @AppStorage("ownVPN") private var ownVPN = true
    @State private var vpnUp = false
    @State private var asked = false
    @State private var importing = false
    @State private var importError: String?
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private enum Step: Int, CaseIterable, Identifiable {
        case access, pair, vpn, connect
        var id: Int { rawValue }

        var title: String {
            switch self {
            case .access: return L("Allow access")
            case .pair: return L("Pair this iPhone")
            case .vpn: return L("Allow the VPN")
            case .connect: return L("Connect")
            }
        }
    }

    var body: some View {
        if embedded {
            content
        } else {
            NavigationStack {
                content.toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Later"), action: finish) }
                }
            }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(current == nil ? L("You are all set") : L("Set up Lochanger"))
                        .font(.largeTitle.weight(.bold)).fontWidth(.expanded)
                    Text(current.map { L("Step \($0.rawValue + 1) of \(Step.allCases.count)") }
                         ?? L("Pick a place on the map, then tap Set here."))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 12)
                ForEach(Step.allCases) { row($0) }
                if current == nil {
                    Button(L("Start using Lochanger"), action: finish).buttonStyle(PrimaryButton()).padding(.top, 12)
                }
            }
            .padding(20)
            .animation(.snappy(duration: 0.3), value: current)
        }
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.success, trigger: current?.rawValue)
        .onAppear {
            refresh()
            // Turning on Developer Mode restarts the iPhone, so pick up where the user left off.
            if verifier.answered, !isDone(.access) {
                asked = true
                verifier.start()
                probe.start()
            }
        }
        .onReceive(clock) { _ in refresh() }
        .onDisappear { probe.stop() }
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

    // MARK: Progress

    private func isDone(_ step: Step) -> Bool {
        switch step {
        // Pairing cannot work without Local Network, so a paired phone has it.
        case .access: return verifier.answered && (probe.granted || pairer.paired)
        case .pair: return pairer.paired
        case .vpn: return vpnUp || !ownVPN || engine.phase == .connected
        case .connect: return engine.phase == .connected
        }
    }

    private var current: Step? { Step.allCases.first { !isDone($0) } }

    private func refresh() {
        let up = vt_is_local_ip(LocalVPN.deviceIP) != 0
        if up != vpnUp { vpnUp = up }
    }

    // MARK: Rows

    private func row(_ step: Step) -> some View {
        let done = isDone(step)
        let open = step == current
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: done ? "checkmark.circle.fill" : "\(step.rawValue + 1).circle\(open ? ".fill" : "")")
                    .font(.title2)
                    .foregroundStyle(done ? Theme.real : open ? Theme.fake : Color.secondary)
                Text(step.title).font(.headline).foregroundStyle(open || done ? Color.primary : Color.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(done ? L("Done") : "")
            if open { detail(step) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground).opacity(open ? 1 : 0.5),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder private func detail(_ step: Step) -> some View {
        switch step {
        case .access: access
        case .pair: pair
        case .vpn: vpn
        case .connect: connect
        }
    }

    @ViewBuilder private var access: some View {
        text(L("Lochanger needs Local Network to reach this iPhone's own developer service, and Location to show whether simulation works."))
        if probe.failed {
            text(L("Local Network seems to be off. Turn it on, then come back."))
            Button(L("Open Lochanger's permissions"), action: SystemLink.app).buttonStyle(PrimaryButton())
            Button(L("Check again")) { probe.start() }.buttonStyle(QuietButton())
        } else {
            Button(asked ? L("Waiting for your answer") : L("Allow access")) {
                asked = true
                verifier.start()
                probe.start()
            }
            .buttonStyle(PrimaryButton())
            .disabled(asked)
        }
    }

    @ViewBuilder private var pair: some View {
        if !Pairer.onDevice {
            text(L("Pairing on the device needs iOS 27. On this version, make an RPPairing file with iLoader on a computer, send it to this iPhone and import it."))
            Button(L("Import a pairing file")) { importing = true }.buttonStyle(PrimaryButton())
            Button(L("Get iLoader for your computer")) { UIApplication.shared.open(Pairer.computerTool) }
                .buttonStyle(QuietButton())
            if let importError = importError { Text(importError).font(.footnote).foregroundStyle(.red) }
        } else if pairer.running {
            GuideStep(number: 1, text: L("Open Settings > Privacy & Security > Developer Mode."))
            GuideStep(number: 2, text: L("If Developer Mode is off, turn it on. Your iPhone restarts, then open Lochanger again."))
            GuideStep(number: 3, text: L("Choose to pair with Lochanger, then come back here."))
            if let pin = pairer.pin { Text(L("If asked for a code: \(pin)")).font(.headline.monospacedDigit()) }
            Button(L("Open the Settings app"), action: SystemLink.settings).buttonStyle(PrimaryButton())
            Button(L("Cancel pairing")) { pairer.cancel() }.buttonStyle(QuietButton())
        } else {
            text(L("Your iPhone must trust Lochanger once. This happens in iPhone Settings and takes about a minute."))
            Button(L("Start pairing")) { pairer.start() }.buttonStyle(PrimaryButton())
        }
    }

    @ViewBuilder private var vpn: some View {
        text(L("This VPN stays on your iPhone. It lets Lochanger talk to the same device, and nothing is sent to a server."))
        Button(L("Allow the VPN")) {
            engine.connect()
            LocalVPN.shared.start()
        }
        .buttonStyle(PrimaryButton())
        Button(L("I use LocalDevVPN")) { ownVPN = false }.buttonStyle(QuietButton())
    }

    @ViewBuilder private var connect: some View {
        if engine.blocked {
            text(L("iOS is blocking the connection, which is common on cellular data. Turn Airplane Mode on for a few seconds, then off."))
            text(L("Add this shortcut so it happens by itself from now on."))
            Button(L("Get the shortcut"), action: SystemLink.reconnectShortcut).buttonStyle(PrimaryButton())
        } else {
            HStack(spacing: 12) {
                ProgressView()
                text(engine.phase == .off ? L("Not connected") : engine.detail)
            }
        }
        if engine.phase == .off {
            Button(L("Connect")) { engine.connect() }.buttonStyle(PrimaryButton())
        }
    }

    private func text(_ value: String) -> some View {
        Text(value).font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }
}
