import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    var body: some View {
        Button("Done") { model.showSettings = false }.padding()
    }
}
