import CosmoCore
import SwiftUI

struct StatsView: View {
    @Bindable var model: AppModel
    var body: some View { Text("Stats").foregroundStyle(Theme.meta) }
}
