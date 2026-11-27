import CosmoCore
import KeyboardShortcuts
import ServiceManagement
import SwiftUI

/// MVP settings: capture hotkey, Push strength, launch at login.
struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var strength = 3.0          // 1 Gentle … 3 Max; stored as push multiplier 4 - strength
    @State private var calendarId = ""
    @AppStorage("accent") private var accent = "crimson"
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Settings").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Done") { model.showSettings = false }.buttonStyle(CosmoButtonStyle(height: 30, fontSize: 12))
            }
            group("Capture") {
                row("Hotkey") { KeyboardShortcuts.Recorder(for: .capture) }
            }
            group("Appearance") {
                row("Theme") {
                    Picker("", selection: $accent) {
                        ForEach(Theme.themes, id: \.1) { Text($0.0).tag($0.1) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            if let cal = model.calendar, cal.hasAccess {
                group("Calendar") {
                    row("New events go to") {
                        Picker("", selection: $calendarId) {
                            Text("Default").tag("")
                            ForEach(cal.writableCalendars, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
            }
            group("On-device model") {
                row("Apple Intelligence") { Text(CaptureLLM.status).font(.system(size: 12)).foregroundStyle(Theme.meta) }
                row("Calls today") { Text("\(model.store.llmCallsToday())").font(Theme.mono(12)).foregroundStyle(Theme.meta) }
            }
            group("Nagging") {
                row("Push strength") {
                    HStack(spacing: 8) {
                        Text("Gentle").font(.system(size: 12)).foregroundStyle(Theme.meta).fixedSize()
                        Slider(value: $strength, in: 1...3).frame(width: 120).tint(Theme.text.opacity(0.8))
                        Text("Max").font(.system(size: 12)).foregroundStyle(Theme.meta).fixedSize()
                    }
                }
            }
            group("General") {
                row("Launch at login") {
                    Toggle("", isOn: $launchAtLogin).toggleStyle(.switch).tint(Theme.green).labelsHidden()
                }
            }
        }
        .foregroundStyle(Theme.text)
        .onAppear {
            strength = 4 - ((try? model.store.setting("push")).flatMap(Double.init) ?? 1)
            calendarId = model.calendar?.targetCalendarId ?? ""
        }
        .onChange(of: calendarId) { _, id in model.calendar?.targetCalendarId = id }
        .onChange(of: strength) { _, v in try? model.store.setSetting("push", String(4 - v)) }
        .onChange(of: launchAtLogin) { _, on in
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Cosmo launch at login: \(error)")
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }

    private func group(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).kerning(0.9).foregroundStyle(Theme.meta)
                .padding(.leading, 4)
            VStack(spacing: 0) { rows() }.card(14)
        }
    }

    private func row(_ label: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            control()
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }
}
