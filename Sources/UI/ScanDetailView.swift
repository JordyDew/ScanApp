import SwiftUI
import UIKit

/// Eén scan: pagina's toevoegen, delen als pdf of als afbeeldingen, hernoemen, pagina's of de scan verwijderen.
struct ScanDetailView: View {
    let documentID: UUID
    @EnvironmentObject private var store: ScanStore
    @Environment(\.dismiss) private var dismiss

    @State private var activeScan: ActiveScan?
    @State private var shareItems: ShareItems?
    @State private var preparing = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false

    var body: some View {
        if let doc = store.document(documentID) {
            List {
                Section {
                    Text("\(doc.name), \(pagesText(doc.pages.count))")
                        .font(.headline)
                    if store.buildingPDF.contains(documentID) {
                        Text("Pdf wordt gemaakt")
                    }
                }

                Section("Acties") {
                    Button {
                        activeScan = ActiveScan(id: documentID)
                    } label: {
                        Label("Pagina's toevoegen", systemImage: "plus.viewfinder")
                    }

                    Button {
                        sharePDF()
                    } label: {
                        Label("Delen als pdf", systemImage: "doc.richtext")
                    }
                    .disabled(preparing || doc.pages.isEmpty)
                    .accessibilityHint("Bijvoorbeeld naar OneDrive, Mail of Bestanden.")

                    Button {
                        shareImages()
                    } label: {
                        Label("Delen als afbeeldingen", systemImage: "photo.on.rectangle")
                    }
                    .disabled(preparing || doc.pages.isEmpty)

                    Button {
                        newName = doc.name
                        renaming = true
                    } label: {
                        Label("Hernoemen", systemImage: "pencil")
                    }

                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Scan verwijderen", systemImage: "trash")
                    }
                }

                Section("Pagina's") {
                    ForEach(Array(doc.pages.enumerated()), id: \.element) { index, _ in
                        Text("Pagina \(index + 1)")
                    }
                    .onDelete { offsets in
                        store.deletePages(at: offsets, of: documentID)
                        UIAccessibility.post(notification: .announcement, argument: "Pagina verwijderd")
                    }
                }
            }
            .navigationTitle(doc.name)
            .navigationBarTitleDisplayMode(.inline)
            .overlay {
                if preparing {
                    ProgressView("Bezig met voorbereiden")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .alert("Hernoemen", isPresented: $renaming) {
                TextField("Naam", text: $newName)
                Button("Bewaren") { store.rename(documentID, to: newName) }
                Button("Annuleren", role: .cancel) {}
            }
            .confirmationDialog("\(doc.name) verwijderen? Dit kan niet ongedaan gemaakt worden.",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Verwijderen", role: .destructive) {
                    store.delete(documentID)
                    dismiss()
                }
                Button("Annuleren", role: .cancel) {}
            }
            .sheet(item: $shareItems) { items in
                ActivityView(items: items.urls)
            }
            .fullScreenCover(item: $activeScan) { scan in
                ScanView(documentID: scan.id, store: store)
                    .environmentObject(store)
            }
        } else {
            Text("Deze scan bestaat niet meer.")
        }
    }

    private func sharePDF() {
        preparing = true
        store.ensurePDF(documentID) { url in
            preparing = false
            if let url {
                shareItems = ShareItems(urls: [url])
            } else {
                UIAccessibility.post(notification: .announcement, argument: "Pdf maken mislukt")
            }
        }
    }

    private func shareImages() {
        let urls = store.prepareImagesForSharing(documentID)
        if urls.isEmpty {
            UIAccessibility.post(notification: .announcement, argument: "Geen afbeeldingen gevonden")
        } else {
            shareItems = ShareItems(urls: urls)
        }
    }
}

struct ShareItems: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Het gewone deelmenu van iOS (OneDrive, Mail, Bewaar in Bestanden ...).
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
