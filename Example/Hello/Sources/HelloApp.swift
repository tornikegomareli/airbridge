import OSLog
import SwiftUI

private let logger = Logger(subsystem: "dev.airbridge.hello", category: "app")

@main
struct HelloApp: App {
    init() {
        #if DEBUG
        // The address of the airbridge server, from the AIRBRIDGE_SERVER value in project.yml.
        if let address = Bundle.main.object(forInfoDictionaryKey: "AirBridgeServer") as? String,
           let server = URL(string: address) {
            AirBridgeLog.start(server: server)
        }
        #endif
        print("hello from print")
        logger.notice("hello from Logger")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var taps = 0

    var body: some View {
        VStack(spacing: 16) {
            Text("AirBridge Hello")
                .font(.title)
            Text("Installed by airbridge")
                .foregroundStyle(.secondary)
            Text("Taps: \(taps)")
            Button("Tap") {
                taps += 1
                print("tap \(taps) from print")
                logger.notice("tap \(taps) from Logger")
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
