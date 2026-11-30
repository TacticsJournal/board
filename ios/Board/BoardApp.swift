import SwiftUI

@main
struct BoardApp: App {
    @State private var editor = Editor()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(editor: editor)
                .onChange(of: phase) { _, now in if now != .active { editor.saveNow() } }
        }
    }
}
