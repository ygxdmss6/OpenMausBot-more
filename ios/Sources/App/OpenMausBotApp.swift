import SwiftUI
import OpenMausBotCore

@main
struct OpenMausBotApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(store.appearance.colorScheme)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { _, phase in
                    store.handleScenePhase(phase)
                }
                .task {
                    await store.bootstrap()
                }
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            if store.isPaired {
                ConversationListView()
            } else {
                PairingFlowView()
            }
        }
        .animation(.easeInOut(duration: 0.22), value: store.isPaired)
    }
}
