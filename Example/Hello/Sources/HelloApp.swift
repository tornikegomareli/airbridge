import OSLog
import SwiftUI

private let logger = Logger(subsystem: "dev.airbridge.hello", category: "app")

@main
struct HelloApp: App {
    init() {
        #if DEBUG
        // Replace the host with your Mac's tailnet name. 'airbridge doctor' prints it.
        AirBridgeLog.start(server: URL(string: "https://mac.example.ts.net:47443")!)
        #endif
        print("hello from print, cellular build")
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
            Text("Delivered over cellular")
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
