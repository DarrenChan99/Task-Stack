import CosmoCore
import AppKit
import SwiftUI

enum Fmt {
    /// 135 → "2h 15m", 65 → "1h 05m", 45 → "45m"
    static func duration(_ min: Int) -> String {
        min < 60 ? "\(min)m" : String(format: "%dh %02dm", min / 60, min % 60)
    }

    /// Short estimate for rows: 120 → "2h", 90 → "90m"
    static func estimate(_ min: Int) -> String {
        min >= 120 && min % 60 == 0 ? "\(min / 60)h" : "\(min)m"
    }

    /// "9:00p"
    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mma"
        return f.string(from: d).lowercased().replacingOccurrences(of: "m", with: "")
    }

    static func weekday(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated)) }

    /// "Due 9:00p" today, "Due Sat 9:00a" otherwise, "Overdue · 9:00a" in the past.
    static func due(_ d: Date, now: Date) -> String {
        let cal = Calendar.current
        if d < now { return cal.isDate(d, inSameDayAs: now) ? "Was due \(time(d))" : "Was due \(weekday(d)) \(time(d))" }
        return cal.isDate(d, inSameDayAs: now) ? "Due \(time(d))" : "Due \(weekday(d)) \(time(d))"
    }
}

struct TodayView: View {
    @Bindable var model: AppModel
    @State private var showComing = false

    var body: some View {
        let g = model.groups
        VStack(alignment: .leading, spacing: 12) {
            ProgressHeader(progress: Progress.make(g, checkedHabits: model.checkedToday))
            if !model.toSort.isEmpty {
                Button { model.openCheckIn(at: .sort) } label: {
                    Label("\(model.toSort.count) to sort", systemImage: "tray")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Theme.accent.opacity(0.12), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Calendar entries Cosmo couldn't place")
            }
            VStack(alignment: .leading, spacing: 14) {
                if !g.keyComing.isEmpty {
                    VStack(alignment: .leading, spacing: 6) { ForEach(g.keyComing) { KeyRow(item: $0, model: model) } }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
                }
                if !g.prep.isEmpty {
                    Section(icon: "diamond.fill", tint: Theme.accent, name: "Prep",
                            total: Fmt.duration(g.prep.filter { $0.completedAt == nil }.map(\.estimateMin).reduce(0, +))) {
                        VStack(spacing: 8) { ForEach(g.prep) { PrepCard(item: $0, model: model) } }
                    }
                }
                if !g.focus.isEmpty {
                    Section(icon: "scope", tint: Theme.amber, name: "Focus",
                            total: Fmt.duration(g.focus.filter { $0.completedAt == nil }.map(\.estimateMin).reduce(0, +))) {
                        VStack(spacing: 8) { ForEach(g.focus) { FocusCard(item: $0, model: model) } }
                    }
                }
                if !g.tasks.isEmpty {
                    Section(icon: "checkmark", tint: nil, name: "Tasks",
                            total: Fmt.duration(g.tasks.filter { $0.completedAt == nil }.map(\.estimateMin).reduce(0, +))) {
                        VStack(spacing: 0) { ForEach(g.tasks) { TaskRow(item: $0, model: model) } }
                    }
                }
                if !g.habits.isEmpty {
                    Section(icon: "arrow.triangle.2.circlepath", tint: Theme.green, name: "Habits",
                            total: "\(g.habits.filter { model.checkedToday.contains($0.id!) }.count) of \(g.habits.count)") {
                        VStack(spacing: 0) { ForEach(g.habits) { TaskRow(item: $0, model: model) } }
                    }
                }
                let upcoming = model.upcoming
                if !upcoming.isEmpty {
                    Section(icon: showComing ? "chevron.down" : "chevron.right", tint: nil, name: "Coming up",
                            total: "\(upcoming.count)") {
                        if showComing { VStack(spacing: 0) { ForEach(upcoming) { ComingUpLine(row: $0, now: model.now) } } }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.easeOut(duration: 0.18)) { showComing.toggle() } }
                    .accessibilityAddTraits(.isButton)
                }
            }
            BottomPill(model: model)
        }
    }
}

private struct ProgressHeader: View {
    let progress: CosmoCore.Progress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(progress.done) of \(progress.total) done").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(progress.percent)%").font(Theme.mono(12)).foregroundStyle(Theme.meta)
            }
            GeometryReader { geo in
                let gaps = CGFloat(max(progress.segments.count - 1, 0)) * 2
                let total = CGFloat(progress.segments.map(\.weight).reduce(0, +))
                HStack(spacing: 2) {
                    ForEach(Array(progress.segments.enumerated()), id: \.offset) { _, s in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(s.done ? Theme.green : s.isFocus ? Theme.amber.opacity(0.35) : Color.white.opacity(0.14))
                            .frame(width: total > 0 ? max(0, (geo.size.width - gaps) * CGFloat(s.weight) / total) : 0)
                    }
                }
            }
            .frame(height: 8)
        }
        .padding(.horizontal, 2)
    }
}

private struct Section<Content: View>: View {
    let icon: String
    let tint: Color?
    let name: String
    let total: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(tint ?? Theme.text)
                    .frame(width: 22, height: 22)
                    .background((tint ?? .white).opacity(tint == nil ? 0.1 : 0.15), in: RoundedRectangle(cornerRadius: 7))
                Text(name).font(.system(size: 13, weight: .semibold))
                Spacer()
                if let total { Text(total).font(Theme.mono(12)).foregroundStyle(Theme.meta) }
            }
            .padding(.horizontal, 4).padding(.bottom, 6)
            content
        }
    }
}

/// Round check for tasks, rounded square for habits, select box in multi-select.
private struct CheckButton: View {
    let item: Item
    @Bindable var model: AppModel

    var body: some View {
        let id = item.id ?? -1
        if model.selecting {
            let on = model.selection.contains(id)
            Button { model.toggleSelect(item) } label: {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(on ? Theme.text : Theme.text.opacity(0.45), lineWidth: 1.5)
                    .background(on ? Theme.text : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .frame(width: 18, height: 18)
                    .frame(width: 28, height: 28).contentShape(Rectangle())   // clear fill isn't hit-testable; the whole square is
            }
            .buttonStyle(.plain)
            .accessibilityLabel(on ? "Selected" : "Select")
        } else {
            let done = item.kind == .habit ? model.checkedToday.contains(id) : item.completedAt != nil
            Button {
                // Haptic only on the click that completes; same frame as the fill.
                if !done { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
                // Done rows sort to the bottom: let the check play in place, then slide the row there.
                withAnimation(.spring(response: 0.4, dampingFraction: 1).delay(0.35)) { model.toggleDone(item) }
            } label: {
                Group {
                    if item.kind == .habit { CheckGlyph(shape: RoundedRectangle(cornerRadius: 6), done: done) }
                    else { CheckGlyph(shape: Circle(), done: done) }
                }
                .frame(width: 28, height: 28).contentShape(Rectangle())   // an empty ring only catches clicks on its 1.5pt stroke otherwise
            }
            .buttonStyle(PressShrink())
            .accessibilityLabel(done ? "Mark not done" : "Complete \(item.title)")
        }
    }
}

/// Check: fill springs in (slight overshoot), tick draws itself, a ring pulses out.
/// Uncheck: quiet reverse, no bounce, no ring. Reduce Motion: cross-fade only.
private struct CheckGlyph<S: InsettableShape>: View {
    let shape: S
    let done: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = 0

    var body: some View {
        let fade = Animation.easeInOut(duration: 0.15)
        ZStack {
            shape.strokeBorder(done ? Theme.green : Theme.text.opacity(0.45), lineWidth: 1.5)
            shape.fill(Theme.green)
                .scaleEffect(done || reduceMotion ? 1 : 0.3)
                .opacity(done ? 1 : 0)
                .animation(reduceMotion ? fade : done ? .spring(response: 0.3, dampingFraction: 0.6) : .easeOut(duration: 0.15), value: done)
            CheckShape()
                .trim(from: 0, to: done || reduceMotion ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .opacity(done ? 1 : 0)
                .animation(reduceMotion ? fade : done ? .easeOut(duration: 0.22).delay(0.08) : .easeOut(duration: 0.1), value: done)
        }
        .frame(width: 18, height: 18)
        .background {
            if !reduceMotion {
                shape.stroke(Theme.green, lineWidth: 1.5)
                    .keyframeAnimator(initialValue: 0.0, trigger: burst) { ring, t in
                        ring.scaleEffect(1 + t * 0.8).opacity(t == 0 ? 0 : (1 - t) * 0.7)
                    } keyframes: { _ in
                        CubicKeyframe(1.0, duration: 0.45)
                    }
            }
        }
        .onChange(of: done) { was, now in if now && !was { burst += 1 } }
    }
}

private struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.width * 0.28, y: r.height * 0.53))
            p.addLine(to: CGPoint(x: r.width * 0.44, y: r.height * 0.68))
            p.addLine(to: CGPoint(x: r.width * 0.73, y: r.height * 0.36))
        }
    }
}

/// Feedback on press, not release.
private struct PressShrink: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// select · snooze · delete, shown on hover.
private struct HoverActions: View {
    let item: Item
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            icon("square", "Select") { model.toggleSelect(item) }
            if item.completedAt == nil { icon("alarm", "Snooze") { model.snooze(item) } }
            icon("trash", "Delete") { model.delete([item.id!]) }
        }
    }

    private func icon(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 12.5)).foregroundStyle(Theme.text.opacity(0.75))
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(HoverIconStyle())
        .accessibilityLabel(label)
        .help(label)
    }
}

private struct HoverIconStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(hover || configuration.isPressed ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
            .onHover { hover = $0 }
    }
}

/// Rows with snoozeCount > 2 get the red inset outline. No label.
private struct Ignored: ViewModifier {
    let on: Bool
    let radius: CGFloat
    func body(content: Content) -> some View {
        if on {
            content
                .background(Theme.red.opacity(0.06), in: RoundedRectangle(cornerRadius: radius))
                .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.red.opacity(0.85), lineWidth: 1.5))
        } else {
            content
        }
    }
}

/// ⌘-click enters multi-select; a plain click while selecting toggles the row.
private struct RowClicks: ViewModifier {
    let item: Item
    @Bindable var model: AppModel
    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                if model.selecting || NSEvent.modifierFlags.contains(.command) { model.toggleSelect(item) }
            }
    }
}

private struct FocusCard: View {
    let item: Item
    @Bindable var model: AppModel
    @State private var hover = false

    var body: some View {
        let done = item.completedAt != nil
        HStack(spacing: 12) {
            CheckButton(item: item, model: model)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1).truncationMode(.tail)
                    .strikethrough(done)
                    .foregroundStyle(done ? Theme.text.opacity(0.5) : Theme.text)
                    .animation(.easeOut(duration: 0.25), value: done)
                if let due = item.dueAt { Text(Fmt.due(due, now: model.now)).font(.system(size: 12)).foregroundStyle(Theme.meta) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if hover && !model.selecting && !done { HoverActions(item: item, model: model) }
            Text(Fmt.estimate(item.estimateMin)).font(Theme.mono(13, .bold)).foregroundStyle(Theme.amber)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.amber.opacity(hover || model.selection.contains(item.id ?? -1) ? 0.12 : 0.07), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.amber.opacity(0.28)))
        .modifier(Ignored(on: item.snoozeCount > 2 && !done, radius: 16))
        .opacity(done ? 0.7 : 1)
        .onHover { hover = $0 }
        .modifier(RowClicks(item: item, model: model))
    }
}

/// One Key deadline in the Coming up strip; right-click stops or resumes its daily prep.
private struct KeyRow: View {
    let item: Item
    @Bindable var model: AppModel

    var body: some View {
        HStack {
            KeyBadge(item: item, now: model.now)
            Spacer()
            if item.prepMin == 0 { Text("no prep").font(Theme.mono(11)).foregroundStyle(Theme.meta) }
        }
        .contentShape(Rectangle())
        .contextMenu {
            if item.prepMin == 0 { Button("Resume prep") { model.setPrepStopped(item, false) } }
            else { Button("Stop prep") { model.setPrepStopped(item, true) } }
        }
    }
}

/// Today's prep block for a Key commitment: parent countdown, the model's hints, Start / Lock in. Delete = skip today.
private struct PrepCard: View {
    let item: Item
    @Bindable var model: AppModel
    @State private var hover = false

    var body: some View {
        let done = item.completedAt != nil
        let parent = model.parent(of: item)
        let hints = item.notes.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                CheckButton(item: item, model: model)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                        .strikethrough(done).foregroundStyle(done ? Theme.text.opacity(0.5) : Theme.text)
                    if let parent, let due = parent.dueAt {
                        Text("\(parent.title) · \(TodayGrouping.countdown(due, now: model.now))")
                            .font(.system(size: 12)).foregroundStyle(Theme.meta).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if hover && !done {
                    Button { model.delete([item.id!]) } label: {
                        Image(systemName: "trash").font(.system(size: 12.5)).foregroundStyle(Theme.text.opacity(0.75))
                            .frame(width: 26, height: 26).contentShape(Rectangle())
                    }
                    .buttonStyle(HoverIconStyle()).accessibilityLabel("Skip today").help("Skip today")
                }
                Text(Fmt.estimate(item.estimateMin)).font(Theme.mono(13, .bold)).foregroundStyle(Theme.accent)
            }
            if !done {
                ForEach(Array(hints.prefix(3).enumerated()), id: \.offset) { _, h in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("–").foregroundStyle(Theme.meta)
                        Text(h).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12)).padding(.leading, 30)
                }
                HStack(spacing: 6) {
                    if item.scheduledStart == nil {
                        Button("Start") { model.start(item) }.buttonStyle(CosmoButtonStyle(height: 26, fontSize: 12, radius: 13))
                    } else {
                        Text("Started \(Fmt.time(item.scheduledStart!))").font(Theme.mono(11)).foregroundStyle(Theme.meta)
                    }
                    if !model.lockedIn {
                        Button("Lock in") { model.start(item, lockIn: true) }
                            .buttonStyle(CosmoButtonStyle(height: 26, fontSize: 12, radius: 13))
                    }
                }
                .padding(.leading, 30)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.accent.opacity(hover ? 0.12 : 0.07), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.accent.opacity(0.28)))
        .opacity(done ? 0.7 : 1)
        .onHover { hover = $0 }
    }
}

private struct TaskRow: View {
    let item: Item
    @Bindable var model: AppModel
    @State private var hover = false

    var body: some View {
        let done = item.kind == .habit ? model.checkedToday.contains(item.id ?? -1) : item.completedAt != nil
        let picked = model.selection.contains(item.id ?? -1)
        HStack(spacing: 12) {
            CheckButton(item: item, model: model)
            Text(item.title)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1).truncationMode(.tail)
                .strikethrough(done)
                .foregroundStyle(done ? Theme.text.opacity(0.5) : Theme.text)
                .animation(.easeOut(duration: 0.25), value: done)
                .frame(maxWidth: .infinity, alignment: .leading)
            if hover && !model.selecting && !done { HoverActions(item: item, model: model) }
            trailing
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.white.opacity(picked ? 0.1 : hover ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 12))
        .modifier(Ignored(on: item.snoozeCount > 2 && !done, radius: 12))
        .onHover { hover = $0 }
        .modifier(RowClicks(item: item, model: model))
    }

    @ViewBuilder private var trailing: some View {
        if item.kind == .habit {
            HStack(spacing: 2) {
                ForEach(Array(model.streak(item.id ?? -1).enumerated()), id: \.offset) { _, on in
                    RoundedRectangle(cornerRadius: 2).fill(on ? Theme.green : Color.white.opacity(0.14)).frame(width: 7, height: 7)
                }
            }
            .accessibilityHidden(true)
        } else {
            Text(meta).font(Theme.mono(12)).foregroundStyle(Theme.meta)
        }
    }

    private var meta: String {
        var parts: [String] = []
        if item.kind == .reminder, let due = item.dueAt { parts.append(Fmt.time(due)) }
        if item.estimateMin > 0 { parts.append(Fmt.estimate(item.estimateMin)) }
        if item.kind == .task, let due = item.dueAt, !Calendar.current.isDateInToday(due) { parts.append(Fmt.weekday(due)) }
        return parts.joined(separator: " · ")
    }
}

/// Items show their estimate; calendar events are read-only with a calendar-colour dot and their time.
struct ComingUpLine: View {
    let row: UpcomingRow
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            let today = Calendar.current.isDate(row.date, inSameDayAs: now)
            Text(today ? "Today" : Fmt.weekday(row.date)).font(Theme.mono(12)).foregroundStyle(Theme.meta)
                .frame(width: 42, alignment: .leading)
            if case .event(let e) = row {
                Circle().fill(Color(hex: e.colorHex)).frame(width: 7, height: 7)
            }
            Text(row.title).font(.system(size: 13)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            switch row {
            case .item(let item):
                Text(Fmt.estimate(item.estimateMin)).font(Theme.mono(12))
                    .foregroundStyle(item.estimateMin >= 60 ? Theme.amber : Theme.green)
            case .event(let e):
                Text(e.isAllDay ? "all day" : Fmt.time(e.start)).font(Theme.mono(12)).foregroundStyle(Theme.meta)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }
}

/// "Talk or type" add field · multi-select bar · undo toast.
private struct BottomPill: View {
    @Bindable var model: AppModel
    @State private var draft = ""

    var body: some View {
        Group {
            if model.selecting {
                HStack(spacing: 4) {
                    Text("\(model.selection.count) selected").font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Done") { model.completeSelected() }.buttonStyle(pillButton)
                    Button("Snooze") { model.snoozeSelected() }.buttonStyle(pillButton)
                    Button { model.delete(Array(model.selection)) } label: { Image(systemName: "trash").frame(width: 30, height: 30).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Delete selected")
                }
                .padding(.leading, 14).padding(6)
                .background(Theme.text.opacity(0.12), in: Capsule())
                .glassEffect(.regular, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.hairline))
            } else if let toast = model.toast {
                HStack(spacing: 10) {
                    Text(toast.text).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Undo") { model.undoDelete() }.buttonStyle(pillButton)
                }
                .padding(.leading, 14).padding(6)
                .card(999)
            } else {
                // Typing here saves inline; the dot opens the dictation pill.
                HStack(spacing: 10) {
                    Button { model.onCapture() } label: {
                        Circle().fill(Theme.accent).frame(width: 9, height: 9).frame(width: 20, height: 20).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dictate")
                    .help("Dictate (⌥Space)")
                    TextField("", text: $draft, prompt: Text("Talk or type").foregroundStyle(Theme.dim))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .tint(Theme.accent)
                        .onSubmit {
                            let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !text.isEmpty else { return }
                            model.onAddText(text)
                            draft = ""
                        }
                }
                .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 6)
                .card(999)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.selecting)
        .animation(.easeOut(duration: 0.18), value: model.toast)
    }

    private var pillButton: CosmoButtonStyle { CosmoButtonStyle(height: 30, fontSize: 12, radius: 15) }
}
