import SwiftUI

@main
struct GrabberApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Grabber", id: "main") {
            ContentView().environment(model).frame(minWidth: 560, minHeight: 380)
        }
        .defaultSize(width: 720, height: 560)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Update yt-dlp…") { model.updateTool() }.disabled(model.isUpdatingTool)
            }
        }
        Settings { SettingsView().environment(model) }
    }
}
