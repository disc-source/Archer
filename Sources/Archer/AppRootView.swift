import SwiftUI
import ConnectionUI
import DebuggerUI

/// The window's content: the debugger workspace while a session is open, the connection screen otherwise.
struct AppRootView: View {
    let coordinator: AppCoordinator

    var body: some View {
        Group {
            if coordinator.isSessionOpen, let session = coordinator.session {
                MainWindowView(store: session)
                    .id(ObjectIdentifier(session))      // fresh view state for each session
            } else {
                StartupConnectionContainer(
                    store: coordinator.connection,
                    status: coordinator.connectionScreenStatus,
                    perspectives: coordinator.startPerspectives,
                    onConnect: { coordinator.start($0) }
                )
            }
        }
        .frame(minWidth: 1100, minHeight: 720)
    }
}
