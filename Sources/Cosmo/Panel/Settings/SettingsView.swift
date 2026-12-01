import CosmoCore
import KeyboardShortcuts
import ServiceManagement
import SwiftUI

/// Capture, Lock in (schedules, push, Distracting list), appearance, calendar, agents, general.
struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var bedtime = 23
    @State private var strength = 3.0          // 1 Gentle … 3 Max; stored as push multiplier 4 - strength
    @State private var calendarId = ""
    @AppStorage("accent") private var accent = "crimson"
    @AppStorage("mascot") private var mascot = "tiger"
    @AppStorage("listenOnOpen") private var listenOnOpen = true
    @State private var schedules: [LockInSchedule] = []
    @State private var distracting: [String] = []
    @State private var newChip = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Settings").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Done") { model.showSettings = false }.buttonStyle(CosmoButtonStyle(height: 30, fontSize: 12))
            }
            AccessibilityBanner()
            group("Capture") {
                row("Hotkey") { KeyboardShortcuts.Recorder(for: .capture) }
                row("Listen on open") { Toggle("", isOn: $listenOnOpen).toggleStyle(.switch).tint(Theme.green).labelsHidden() }
            }
            group("Lock in") {
                ForEach(schedules.indices, id: \.self) { i in scheduleRow(i) }
                row("") {
                    Button("Add schedule") {
                        schedules.append(LockInSchedule(weekdays: "23456", startMin: 17 * 60 + 30, endMin: 21 * 60 + 30))
                    }
                    .buttonStyle(CosmoButtonStyle(kind: .plain, height: 26, fontSize: 12))
                }
                row("Daily focus goal") {
                    Stepper(Fmt.duration(model.focusGoalMin), value: $model.focusGoalMin, in: 30...480, step: 15)
                        .font(Theme.mono(12)).fixedSize()
                }
                row("Push strength") {
                    HStack(spacing: 8) {
                        Text("Gentle").font(.system(size: 12)).foregroundStyle(Theme.meta).fixedSize()
                        Slider(value: $strength, in: 1...3).frame(width: 120).tint(Theme.text.opacity(0.8))
                        Text("Max").font(.system(size: 12)).foregroundStyle(Theme.meta).fixedSize()
                    }
                }
                row("Quiet after bedtime") {
                    Stepper(Self.hourLabel(bedtime), value: $bedtime, in: 20...23)
                        .font(Theme.mono(12)).fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Distracting").font(.system(size: 13))
                    FlowChips(chips: distracting) { key in
                        try? model.store.deleteClassification(key)
                        loadChips()
                    }
                    TextField("Add a site or app (reddit.com, Discord)", text: $newChip)
                        .textFieldStyle(.plain).font(.system(size: 12))
                        .padding(.horizontal, 8).frame(height: 26)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                        .onSubmit(addChip)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
            }
            group("Appearance") {
                row("Theme") {
                    Picker("", selection: $accent) {
                        ForEach(Theme.themes, id: \.1) { Text($0.0).tag($0.1) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                row("Mascot") {
                    HStack(spacing: 8) {
                        MascotView(state: .idle, scale: 2)
                        Picker("", selection: $mascot) {
                            ForEach(MascotState.animals, id: \.self) { Text($0.capitalized).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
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
            if let agents = model.agents { AgentsSection(store: model.store, agents: agents) }
            group("General") {
                row("Launch at login") {
                    Toggle("", isOn: $launchAtLogin).toggleStyle(.switch).tint(Theme.green).labelsHidden()
                }
            }
        }
        .foregroundStyle(Theme.text)
        .onAppear {
            bedtime = (try? model.store.setting("bedtimeHour")).flatMap { $0 }.flatMap(Int.init) ?? 23
            strength = 4 - ((try? model.store.setting("push")).flatMap(Double.init) ?? 1)
            calendarId = model.calendar?.targetCalendarId ?? ""
            schedules = (try? model.store.lockInSchedules()) ?? []
            loadChips()
        }
        .onChange(of: schedules) { _, s in
            try? model.store.replaceLockInSchedules(s)
            model.onLockInSettingsChanged()
        }
        .onChange(of: calendarId) { _, id in model.calendar?.targetCalendarId = id }
        .onChange(of: bedtime) { _, h in try? model.store.setSetting("bedtimeHour", String(h)) }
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

    private func scheduleRow(_ i: Int) -> some View {
        let letters = Array(Calendar.current.veryShortStandaloneWeekdaySymbols.enumerated())   // 1 = Sunday
        return HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(letters, id: \.offset) { d, letter in
                    let on = schedules[i].weekdays.contains(String(d + 1))
                    Button {
                        var set = Set(schedules[i].weekdays.map(String.init))
                        if on { set.remove(String(d + 1)) } else { set.insert(String(d + 1)) }
                        schedules[i].weekdays = set.sorted().joined()
                    } label: {
                        Text(letter).font(Theme.mono(10, .semibold))
                            .frame(width: 18, height: 20)
                            .background(on ? Theme.accent.opacity(0.35) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                            .foregroundStyle(on ? Theme.text : Theme.meta)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 4)
            DatePicker("", selection: minutes(i, \.startMin), displayedComponents: .hourAndMinute).labelsHidden().fixedSize()
            Text("–").foregroundStyle(Theme.meta)
            DatePicker("", selection: minutes(i, \.endMin), displayedComponents: .hourAndMinute).labelsHidden().fixedSize()
            Button { schedules.remove(at: i) } label: { Image(systemName: "xmark").font(.system(size: 10)).frame(width: 20, height: 20).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.meta).accessibilityLabel("Remove schedule")
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }

    /// Minutes-after-midnight ↔ a Date today, for the time pickers.
    private func minutes(_ i: Int, _ kp: WritableKeyPath<LockInSchedule, Int>) -> Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(schedules[i][keyPath: kp]) * 60)
        } set: { d in
            guard schedules.indices.contains(i) else { return }
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            schedules[i][keyPath: kp] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }

    private func loadChips() {
        distracting = ((try? model.store.classifications()) ?? [:]).values
            .filter { $0.source == .list && $0.verdict == .off }.map(\.key).sorted()
    }

    /// "reddit.com" → domain key; "Discord" → its bundle id if the app is installed.
    private func addChip() {
        let text = newChip.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let key: String? = text.contains(".") && !text.contains(" ")
            ? Classifier.key(bundleId: "", url: text.contains("://") ? text : "https://" + text.lowercased())
            : ["/Applications", "/System/Applications"].lazy
                .compactMap { Bundle(path: "\($0)/\(text).app")?.bundleIdentifier }.first
        guard let key, !key.isEmpty else { return }
        try? model.store.setClassification(Classification(key: key, verdict: .off, category: Classifier.rule(key)?.category ?? "Other", source: .list))
        newChip = ""
        loadChips()
    }

    private func group(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).kerning(0.9).foregroundStyle(Theme.meta)
                .padding(.leading, 4)
            VStack(spacing: 0) { rows() }.card(14)
        }
    }

    private static func hourLabel(_ h: Int) -> String { "\(h - 12) pm" }

    private func row(_ label: String,@ViewBuilder _ control: () -> some View) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            control()
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }
}
