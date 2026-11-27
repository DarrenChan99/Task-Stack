import CosmoCore
import SwiftUI

enum Tab: String, CaseIterable { case today = "Today", week = "Week", month = "Month", stats = "Stats" }

struct PanelRootView: View {
    @Bindable var model: AppModel
    @AppStorage("accent") private var accent = "crimson"
    @State private var tab = Tab(rawValue: UserDefaults.standard.string(forKey: "tab")?.capitalized ?? "") ?? .today

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            tabs
            if model.showCheckIn {
                CheckInView(model: model)
            } else if model.showSettings {
                SettingsView(model: model)
            } else {
                switch tab {
                case .today: TodayView(model: model)
                case .week: WeekView(model: model)
                case .month: MonthView(model: model)
                case .stats: StatsView(model: model)
                }
            }
        }
        .padding(18)
        // Ideal height, capped: independent of the window's size, so resizing the window can't feed back.
        .frame(maxWidth: .infinity, maxHeight: PanelController.maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.onPanelHeight($0) }
        .id(accent)   // rebuild children so Theme.accent picks up a theme change
        .background { AuroraBackground() }
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .cosmoGlass()
        .foregroundStyle(Theme.text)
        .onExitCommand {
            if model.selecting { model.endSelection() } else if model.showCheckIn { model.showCheckIn = false } else if model.showSettings { model.showSettings = false } else { model.onClosePanel() }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            MascotView(state: model.mascotState, scale: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.system(size: 17, weight: .semibold))
                let left = model.groups.workLeftMin(checkedHabits: model.checkedToday)
                if left > 0 {
                    (Text(Fmt.duration(left)).font(Theme.mono(12, .semibold)).foregroundColor(Theme.accent)
                        + Text(" of work left").font(.system(size: 12)).foregroundColor(Theme.meta))
                } else {
                    Text("Nothing left today").font(.system(size: 12)).foregroundStyle(Theme.meta)
                }
            }
            Spacer()
            Button { model.onToggleLockIn() } label: {
                Label(model.lockedIn ? "Locked in" : "Lock in", systemImage: model.lockedIn ? "lock.fill" : "lock.open")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.lockedIn ? Theme.accent : Theme.dim)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Color.white.opacity(model.lockedIn ? 0.10 : 0.05), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Lock in: Cosmo steps in when you drift off task")
            Button { model.openCheckIn() } label: {
                Image(systemName: "sun.max").font(.system(size: 15)).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Daily check-in")
            .accessibilityLabel("Daily check-in")
            Button { model.showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 15)).frame(width: 32, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
    }

    @Namespace private var tabNS

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases, id: \.self) { t in
                Button { tab = t; model.showSettings = false; model.showCheckIn = false } label: {
                    Text(t.rawValue)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(t == tab ? Theme.text : Theme.dim)
                        .frame(maxWidth: .infinity).frame(height: 30)
                        .background {
                            if t == tab {
                                RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.12))
                                    .matchedGeometryEffect(id: "tab", in: tabNS)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(t == tab ? .isSelected : [])
            }
        }
        .animation(.spring(duration: 0.3, bounce: 0.15), value: tab)
        .padding(3)
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06)))
    }
}
