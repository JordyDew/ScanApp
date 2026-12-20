import SwiftUI

struct ActiveScan: Identifiable {
    let id: UUID
}

/// Startscherm: nieuwe scan en de lijst met scans.
struct LibraryView: View {
    @EnvironmentObject private var store: ScanStore
    @EnvironmentObject private var router: AppRouter
    @State private var activeScan: ActiveScan?
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        startNewScan()
                    } label: {
                        Label("Nieuwe scan", systemImage: "doc.viewfinder")
                            .font(.title2.bold())
                            .frame(minHeight: 56)
                    }
                }

                Section(store.documents.isEmpty ? "Nog geen scans" : "Scans") {
                    ForEach(store.documents) { doc in
                        NavigationLink(value: doc.id) {
                            VStack(alignment: .leading) {
                                Text(doc.name).font(.headline)
                                Text(pagesText(doc.pages.count)).font(.subheadline)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .navigationTitle("ScanApp")
            .navigationDestination(for: UUID.self) { id in
                ScanDetailView(documentID: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Instellingen", systemImage: "gear")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .fullScreenCover(item: $activeScan) { scan in
                ScanView(documentID: scan.id, store: store)
                    .environmentObject(store)
            }
            .onAppear(perform: handleSiri)
            .onChange(of: router.newScanRequested) { _, _ in handleSiri() }
        }
    }

    private func handleSiri() {
        guard router.newScanRequested else { return }
        router.newScanRequested = false
        if activeScan == nil { startNewScan() }
    }

    private func startNewScan() {
        let doc = store.createDocument()
        activeScan = ActiveScan(id: doc.id)
    }
}

func pagesText(_ count: Int) -> String {
    count == 1 ? "1 pagina" : "\(count) pagina's"
}
