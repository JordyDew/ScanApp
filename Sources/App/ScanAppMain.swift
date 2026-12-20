import AppIntents
import SwiftUI

@main
struct ScanAppMain: App {
    @StateObject private var store = ScanStore()
    @StateObject private var router = AppRouter.shared

    init() {
        SettingsKey.register()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(store)
                .environmentObject(router)
        }
    }
}

/// Gedeelde toestand om vanuit Siri meteen een scan te openen.
@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var newScanRequested = false
}

/// "Hé Siri, start een scan met ScanApp".
struct StartScanIntent: AppIntent {
    static var title: LocalizedStringResource = "Start een scan"
    static var description = IntentDescription("Opent de camera om een nieuw document te scannen.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.newScanRequested = true
        return .result()
    }
}

struct ScanAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartScanIntent(),
            phrases: [
                "Start een scan met \(.applicationName)",
                "Scan met \(.applicationName)",
                "Nieuwe scan in \(.applicationName)",
                "Start \(.applicationName)"
            ],
            shortTitle: "Start een scan",
            systemImageName: "doc.viewfinder"
        )
    }
}
