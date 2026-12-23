import SwiftUI
import UIKit

enum SystemLink {
    /// This app's page in Settings: language, Local Network, Location and Notifications.
    static func app() { open(UIApplication.openSettingsURLString) }

    /// Tries to open Developer Mode directly. The address is not documented by Apple,
    /// so fall back to this app's page when iOS refuses it.
    static func developerMode() {
        guard let url = URL(string: "App-prefs:root=Privacy&path=DEVELOPER_MODE") else { return app() }
        UIApplication.shared.open(url) { if !$0 { app() } }
    }

    static func shortcuts() { open("shortcuts://") }

    /// Opens the shared shortcut so the user can add it.
    static func reconnectShortcut() { UIApplication.shared.open(Reconnect.download) }

    private static func open(_ text: String) {
        if let url = URL(string: text) { UIApplication.shared.open(url) }
    }
}

struct GuideView: View {
    @ObservedObject private var pairer = Pairer.shared
    @State private var setupOpen = !Files.hasPairing
    @State private var blockedOpen = false

    var body: some View {
        List {
            Section {
                DisclosureGroup(isExpanded: $setupOpen) {
                    step(1, L("Turn on Wi-Fi, then allow Local Network and Location for Lochanger."))
                    link(L("Open Lochanger's permissions"), "hand.raised.fill", SystemLink.app)
                    step(2, L("In Lochanger, open Settings > Connection and tap Pair on this iPhone."))
                    step(3, L("In iPhone Settings, go to Privacy & Security > Developer Mode and pair with Lochanger."))
                    link(L("Open Developer Mode"), "hammer.fill", SystemLink.developerMode)
                    step(4, L("Come back and allow the VPN. When the status shows Ready, you can set a location."))
                } label: { title(L("First setup"), "checklist") }
            } footer: {
                if pairer.paired { Text(L("This iPhone is already paired.")) }
            }
            Section {
                DisclosureGroup {
                    text(L("Tap the map, search, or paste coordinates or a Google Maps link. Then tap Set here."))
                    text(L("Blue is your real location. Pink is the simulated one."))
                    text(L("Tap the star to save a place. Tap Use real GPS to stop."))
                } label: { title(L("Set a location"), "mappin.and.ellipse") }
                DisclosureGroup {
                    text(L("Choose a place and tap Travel here. Pick how to travel, the speed and what happens on arrival."))
                    text(L("For free movement, tap the game controller and drag the joystick."))
                } label: { title(L("Travel and joystick"), "figure.walk") }
            }
            Section {
                DisclosureGroup(isExpanded: $blockedOpen) {
                    text(L("This is common on cellular data. Turn cellular data off and on, or Airplane Mode on and off, and Lochanger reconnects."))
                    text(L("Add the ready-made shortcut, then tap Reconnect whenever iOS blocks the connection."))
                    link(L("Get the shortcut"), "square.and.arrow.down", SystemLink.reconnectShortcut)
                    NavigationLink { AutomationGuide() } label: {
                        Label(L("Run it when Lochanger opens"), systemImage: "bolt.badge.automatic.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                } label: { title(L("iOS blocks the connection"), "airplane") }
                DisclosureGroup {
                    text(L("VPN does not start: your signing certificate needs the Network Extension entitlement. Without it, turn off the built-in VPN and use LocalDevVPN."))
                    text(L("After restarting your iPhone, connect once with Internet on so the disk image can be mounted again."))
                    text(L("Pairing stops working after you change your passcode: pair again."))
                    text(L("Still stuck: open Settings > Connection > Connection log and share it."))
                } label: { title(L("Other problems"), "wrench.and.screwdriver.fill") }
            }
            Section {
                DisclosureGroup {
                    text(L("Swipe Lochanger away in the app switcher. This restores real GPS and turns off its VPN."))
                    text(L("Keep the app in the background if you want the simulated location to stay."))
                } label: { title(L("Quit the app"), "xmark.circle.fill") }
            } footer: {
                Text(L("Apps can detect simulated locations, and some services restrict accounts for it."))
            }
        }
        .navigationTitle(L("Guide"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func title(_ text: String, _ icon: String) -> some View {
        Label(text, systemImage: icon).font(.headline).padding(.vertical, 4)
    }

    private func text(_ value: String) -> some View { Text(value).font(.subheadline) }

    private func step(_ number: Int, _ value: String) -> some View { GuideStep(number: number, text: value) }

    private func link(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(name, systemImage: icon).font(.subheadline.weight(.semibold)) }
    }
}

struct GuideStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(Theme.fake)
            Text(text).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}

/// iOS does not let anyone share an automation by link, only the shortcut it runs,
/// so the automation itself has to be added by hand once.
struct AutomationGuide: View {
    var body: some View {
        List {
            Section {
                GuideStep(number: 1, text: L("Add the shortcut."))
                Button(action: SystemLink.reconnectShortcut) {
                    Label(L("Get the shortcut"), systemImage: "square.and.arrow.down")
                }
                GuideStep(number: 2, text: L("In Shortcuts, open Automation, tap + and choose App."))
                Button(action: SystemLink.shortcuts) {
                    Label(L("Open Shortcuts"), systemImage: "square.2.layers.3d.fill")
                }
                GuideStep(number: 3, text: L("Choose Lochanger, Is Opened and Run Immediately, then tap Next."))
                GuideStep(number: 4, text: L("Choose \(Reconnect.shortcut)."))
            } footer: {
                Text(L("iOS cannot share automations by link, so this part is done by hand once."))
            }
            Section {
                Text(L("It runs every time you open Lochanger, so cellular data drops for a few seconds. Lochanger connects during that moment."))
                Text(L("If the shortcut contains Open Lochanger, remove that step so it does not start itself again."))
            }
            .font(.subheadline)
        }
        .navigationTitle(L("Automation"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
