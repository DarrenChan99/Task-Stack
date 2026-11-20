import CosmoCore
import SwiftUI

struct WeekView: View {
    @Bindable var model: AppModel
    var body: some View { Text("Week").foregroundStyle(Theme.meta) }
}
