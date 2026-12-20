import SwiftUI
import UIKit

/// Scherm tijdens het scannen.
/// Magische tik (twee keer tikken met twee vingers): foto nemen. Schrobgebaar (Z-vorm met twee vingers): klaar.
struct ScanView: View {
    @StateObject private var session: ScanSession
    @EnvironmentObject private var store: ScanStore
    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var focusCapture: Bool

    init(documentID: UUID, store: ScanStore) {
        _session = StateObject(wrappedValue: ScanSession(documentID: documentID, store: store))
    }

    var body: some View {
        ZStack {
            CameraPreview(session: session.camera.session)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 16) {
                Text(statusLabel)
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel(statusLabel)

                Spacer()

                if session.state == .noPermission {
                    BigButton(title: "Open Instellingen", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }

                if session.hasRejectedPage {
                    BigButton(title: "Toch bewaren", systemImage: "tray.and.arrow.down") {
                        session.keepRejected()
                    }
                    .accessibilityHint("Bewaart de laatste pagina ondanks de waarschuwing.")
                }

                if session.waitingForNextButton {
                    BigButton(title: "Volgende pagina", systemImage: "arrow.right.doc.on.clipboard") {
                        session.nextPage()
                    }
                    .accessibilityHint("Leg eerst de volgende pagina onder de camera.")
                }

                BigButton(title: "Foto nemen", systemImage: "camera") {
                    session.manualCapture()
                }
                .accessibilityHint("Neemt meteen een foto. Werkt ook met de magische tik.")
                .accessibilityFocused($focusCapture)
                .disabled(session.state != .scanning)

                BigButton(title: "Klaar", systemImage: "checkmark") {
                    finish()
                }
                .accessibilityHint("Stopt het scannen en bewaart de pdf.")
            }
            .padding()
        }
        .accessibilityAction(.magicTap) { session.manualCapture() }
        .accessibilityAction(.escape) { finish() }
        .task {
            await session.start()
            focusCapture = true
        }
        .onDisappear { session.stop() }
        .statusBarHidden()
    }

    private var statusLabel: String {
        let pages = session.pageCount == 1 ? "1 pagina" : "\(session.pageCount) pagina's"
        let busy = session.processingCount > 0 ? ", bezig met verwerken" : ""
        return "\(pages)\(busy). \(session.status)"
    }

    private func finish() {
        let count = session.finish()
        let id = session.documentID
        if count == 0 {
            store.removeIfEmpty(id)
            UIAccessibility.post(notification: .announcement, argument: "Scan gestopt. Geen pagina's bewaard.")
        } else {
            let pages = count == 1 ? "1 pagina" : "\(count) pagina's"
            UIAccessibility.post(notification: .announcement, argument: "Scan klaar. \(pages). De pdf wordt bewaard.")
            waitForProcessingThenBuildPDF(id)
        }
        dismiss()
    }

    /// Wacht tot alle foto's verwerkt zijn en maakt dan de pdf.
    private func waitForProcessingThenBuildPDF(_ id: UUID) {
        let session = self.session
        let store = self.store
        Task { @MainActor in
            var tries = 0
            while session.processingCount > 0 && tries < 120 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                tries += 1
            }
            store.rebuildPDF(id)
        }
    }
}

struct BigButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.title2.bold())
                .frame(maxWidth: .infinity, minHeight: 64)
        }
        .buttonStyle(.borderedProminent)
    }
}
