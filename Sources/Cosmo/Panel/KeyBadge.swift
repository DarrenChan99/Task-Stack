import CosmoCore
import SwiftUI

/// A Key commitment wherever a deadline shows: ◆ coloured by weight, title, countdown. Huge gets a filled accent pill.
struct KeyBadge: View {
    let item: Item
    let now: Date
    var compact = false

    static func color(_ weight: Int) -> Color { weight >= 3 ? Theme.accent : weight == 2 ? Theme.amber : Theme.meta }

    var body: some View {
        let huge = item.weight >= 3
        let countdown = item.dueAt.map { TodayGrouping.countdown($0, now: now) } ?? ""
        HStack(spacing: 6) {
            Text("◆").font(.system(size: compact ? 9 : 11)).foregroundStyle(huge ? Theme.text : Self.color(item.weight))
            Text(item.title).font(.system(size: compact ? 12 : 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            if !compact || countdown == "TODAY" {
                Text(countdown).font(Theme.mono(compact ? 10 : 11, countdown == "TODAY" ? .bold : .medium))
                    .foregroundStyle(huge ? Theme.text : countdown == "TODAY" ? Theme.accent : Theme.meta)
            }
        }
        .padding(.horizontal, huge ? 8 : 0).padding(.vertical, huge ? 3 : 0)
        .background(huge ? Theme.accent.opacity(0.85) : .clear, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title), \(countdown)")
    }
}
