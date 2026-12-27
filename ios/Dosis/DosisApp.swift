import SwiftUI

@main
struct DosisApp: App {
    @State private var dispenser: Dispenser
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if targetEnvironment(simulator)
        let link: PumpLink = SimulatedLink()
        #else
        let link: PumpLink = BluetoothLink()
        #endif
        _dispenser = State(initialValue: Dispenser(link: link))
    }

    var body: some Scene {
        WindowGroup {
            PumpsView()
                .environment(dispenser)
                .preferredColorScheme(.light)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { dispenser.refresh() }
        }
        .onChange(of: dispenser.isRunning) { _, running in
            UIApplication.shared.isIdleTimerDisabled = running
        }
    }
}
