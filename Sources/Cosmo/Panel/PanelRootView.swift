import SwiftUI

enum Tab: String, CaseIterable { case today = "Today", week = "Week", month = "Month", stats = "Stats" }

struct PanelRootView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            tabs
            Spacer()
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { AuroraBackground() }
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .cosmoGlass()
        .foregroundStyle(Theme.text)
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.system(size: 17, weight: .semibold))
            }
            Spacer()
        }
    }

    /// Week, Month and Stats are post-MVP: shown disabled.
    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases, id: \.self) { tab in
                Text(tab.rawValue)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tab == .today ? Theme.text : Theme.dim.opacity(0.5))
                    .frame(maxWidth: .infinity).frame(height: 30)
                    .background(tab == .today ? Color.white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 9))
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.06)))
    }
}
