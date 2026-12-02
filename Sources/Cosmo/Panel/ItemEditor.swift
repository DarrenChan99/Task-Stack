import AppKit
import CosmoCore
import SwiftUI

/// Opens the editor of the row this view sits in (set by `.editable`). No @Entry: CommandLineTools has no SwiftUI macro plugin.
private struct OpenEditorKey: EnvironmentKey { static let defaultValue: () -> Void = {} }
extension EnvironmentValues {
    var openEditor: () -> Void {
        get { self[OpenEditorKey.self] }
        set { self[OpenEditorKey.self] = newValue }
    }
}

enum Reschedule {
    /// Later today (+3h, while that's still today) · Tomorrow 9am · Next week (Mon… same weekday +7, 9am).
    static func options(now: Date = .now) -> [(label: String, date: Date)] {
        let cal = Calendar.current
        let nine = cal.date(bySettingHour: 9, minute: 0, second: 0, of: now)!
        let later = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 900).rounded() * 900 + 3 * 3600)
        return (cal.isDate(later, inSameDayAs: now) ? [("Later today", later)] : [])
            + [("Tomorrow 9am", cal.date(byAdding: .day, value: 1, to: nine)!), ("Next week", cal.date(byAdding: .day, value: 7, to: nine)!)]
    }

    /// Calendar imports move in Calendar (sync would move them back); habits have no due date.
    static func allowed(_ item: Item) -> Bool { item.calendarEventId == nil && item.kind != .habit }
}

/// The Reschedule items, for a hover Menu or a context submenu.
struct RescheduleItems: View {
    let item: Item
    let model: AppModel
    @Environment(\.openEditor) private var openEditor

    var body: some View {
        ForEach(Reschedule.options(), id: \.label) { o in Button(o.label) { model.reschedule(item, to: o.date) } }
        Divider()
        Button("Pick date…") { openEditor() }
    }
}

/// Click a row (or right-click › Edit…) to edit it; right-click also has Reschedule ▸ and Delete.
/// `select`: ⌘-click (and any click while selecting) toggles multi-select instead (Today only).
private struct Editable<Extra: View>: ViewModifier {
    let item: Item
    @Bindable var model: AppModel
    var select = false
    @ViewBuilder var extra: Extra
    @State private var editing = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                if select, model.selecting || NSEvent.modifierFlags.contains(.command) { model.toggleSelect(item) } else { editing = true }
            }
            .popover(isPresented: $editing, arrowEdge: .leading) { ItemEditor(item: item, model: model) { editing = false } }
            .contextMenu {
                Button("Edit…") { editing = true }
                if Reschedule.allowed(item), item.completedAt == nil {
                    Menu("Reschedule") { RescheduleItems(item: item, model: model) }
                }
                extra
                Divider()
                Button("Delete", role: .destructive) { model.delete([item.id!]) }
            }
            .environment(\.openEditor) { editing = true }
            .accessibilityAction(named: "Edit") { editing = true }
    }
}

extension View {
    func editable(_ item: Item, _ model: AppModel, select: Bool = false) -> some View {
        modifier(Editable(item: item, model: model, select: select) { EmptyView() })
    }

    func editable(_ item: Item, _ model: AppModel, @ViewBuilder extra: () -> some View) -> some View {
        modifier(Editable(item: item, model: model, extra: extra))
    }
}

/// Title, due (date + time, clearable), estimate, Key (deadlines), Delete. Return or Save keeps it; Esc or clicking away drops it.
struct ItemEditor: View {
    let item: Item
    let model: AppModel
    let done: () -> Void
    @State private var title: String
    @State private var due: Date?
    @State private var estimate: Int
    @State private var key: Bool

    init(item: Item, model: AppModel, done: @escaping () -> Void) {
        self.item = item
        self.model = model
        self.done = done
        _title = State(initialValue: item.title)
        _due = State(initialValue: item.dueAt)
        _estimate = State(initialValue: item.estimateMin)
        _key = State(initialValue: item.isKey)
    }

    private static let chips = [15, 30, 45, 60, 90, 120]
    private var hasEstimate: Bool { item.kind != .deadline && item.kind != .reminder }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Title", text: $title, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 14, weight: .semibold)).lineLimit(1...3)
                .onSubmit(save)
            if item.kind != .habit { dueRow }
            if hasEstimate { estimateRow }
            if item.kind == .deadline {
                Toggle("Key deadline (Cosmo plans daily prep)", isOn: $key).toggleStyle(.switch).controlSize(.small)
                    .font(.system(size: 12))
            }
            HStack {
                Button("Delete", role: .destructive) { done(); model.delete([item.id!]) }
                    .buttonStyle(CosmoButtonStyle(kind: .red, height: 28, fontSize: 12))
                Spacer()
                Button("Cancel") { done() }.buttonStyle(CosmoButtonStyle(kind: .plain, height: 28, fontSize: 12))
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save).buttonStyle(CosmoButtonStyle(kind: .primary, height: 28, fontSize: 12))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    @ViewBuilder private var dueRow: some View {
        HStack(spacing: 8) {
            Text("Due").font(.system(size: 12)).foregroundStyle(Theme.dim).frame(width: 52, alignment: .leading)
            if item.calendarEventId != nil {
                Text(due.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "None").font(.system(size: 12))
                Spacer()
                Text("Move it in Calendar").font(.system(size: 11)).foregroundStyle(Theme.meta)
            } else if let d = due {
                DatePicker("", selection: Binding { d } set: { due = $0 }).labelsHidden().controlSize(.small)
                Spacer()
                Button { due = nil } label: { Image(systemName: "xmark.circle.fill").frame(width: 22, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.meta).help("No due date").accessibilityLabel("Clear due date")
            } else {
                Button("Add due date") { due = Reschedule.options()[0].date }
                    .buttonStyle(CosmoButtonStyle(kind: .plain, height: 24, fontSize: 12))
                Spacer()
            }
        }
    }

    private var estimateRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Takes").font(.system(size: 12)).foregroundStyle(Theme.dim).frame(width: 52, alignment: .leading)
                Stepper(value: $estimate, in: 5...480, step: 5) { Text(Fmt.duration(estimate)).font(Theme.mono(12, .bold)) }
                    .controlSize(.small)
            }
            HStack(spacing: 4) {
                ForEach(Self.chips, id: \.self) { m in
                    Button { estimate = m } label: {
                        Text(Fmt.estimate(m)).font(Theme.mono(11, .semibold))
                            .foregroundStyle(estimate == m ? Theme.text : Theme.dim)
                            .frame(maxWidth: .infinity).frame(height: 24)
                            .background(Color.white.opacity(estimate == m ? 0.16 : 0.06), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func save() {
        done()
        model.edit(item, title: title, due: due, estimate: hasEstimate ? estimate : item.estimateMin, key: key)
    }
}
