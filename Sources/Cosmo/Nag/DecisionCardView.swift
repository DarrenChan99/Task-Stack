import CosmoCore
import SwiftUI

/// After the third snooze: one large "Do it now", three small (Reschedule, Split it up, Drop it). Stays until chosen.
struct DecisionCardView: View {
    let item: Item
    let actions: NagCardActions
    @State private var rescheduling = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(item.title).font(.system(size: 20, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("↻ \(item.snoozeCount)").font(Theme.mono(12, .bold)).foregroundStyle(Theme.redSoft)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .overlay(Capsule().strokeBorder(Theme.red.opacity(0.8), lineWidth: 1.5))
            }
            if let due = item.dueAt { Text(Fmt.due(due, now: .now)).font(.system(size: 14)).foregroundStyle(Theme.dim) }
            Button("Do it now", action: actions.doItNow).buttonStyle(CosmoButtonStyle(kind: .primary, height: 44, fontSize: 14, fill: true))
            HStack(spacing: 8) {
                if rescheduling {
                    ForEach(Self.quickDates(), id: \.label) { option in
                        Button(option.label) { actions.reschedule(option.date) }.buttonStyle(small)
                    }
                } else {
                    Button("Reschedule") { rescheduling = true }.buttonStyle(small)
                    Button("Split it up", action: actions.split).buttonStyle(small)
                    Button("Drop it", action: actions.drop).buttonStyle(CosmoButtonStyle(kind: .plain, height: 32, fontSize: 12, fill: true))
                }
            }
        }
        .padding(18)
        .frame(width: 360)
        .background { AuroraBackground().opacity(0.6) }
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .cosmoGlass()
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.red.opacity(0.85), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.55), radius: 40, y: 30)
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var small: CosmoButtonStyle { CosmoButtonStyle(height: 32, fontSize: 12, fill: true) }

    static func quickDates(now: Date = .now) -> [(label: String, date: Date)] {
        let cal = Calendar.current
        let tonight = cal.date(bySettingHour: 20, minute: 0, second: 0, of: now)!
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.date(bySettingHour: 9, minute: 0, second: 0, of: now)!)!
        let nextWeek = cal.date(byAdding: .day, value: 7, to: cal.date(bySettingHour: 9, minute: 0, second: 0, of: now)!)!
        return (tonight > now ? [("Tonight", tonight)] : []) + [("Tomorrow", tomorrow), ("Next week", nextWeek)]
    }
}
