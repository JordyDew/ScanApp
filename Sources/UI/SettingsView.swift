import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(SettingsKey.autoAdvance) private var autoAdvance = true
    @AppStorage(SettingsKey.tones) private var tones = true
    @AppStorage(SettingsKey.splitBooks) private var splitBooks = false
    @AppStorage(SettingsKey.useLiDAR) private var useLiDAR = true
    @AppStorage(SettingsKey.enhance) private var enhance = true
    @AppStorage(SettingsKey.straighten) private var straighten = true
    @AppStorage(SettingsKey.autoTorch) private var autoTorch = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Vanzelf naar de volgende pagina", isOn: $autoAdvance)
                } footer: {
                    Text("Aan: de app merkt zelf dat je het papier gewisseld hebt. Uit: je tikt na elke pagina op Volgende pagina.")
                }

                Section("Begeleiding") {
                    Toggle("Geluidstonen", isOn: $tones)
                    Toggle("Lamp automatisch aan bij donker", isOn: $autoTorch)
                    Toggle("LiDAR gebruiken", isOn: $useLiDAR)
                }

                Section {
                    Toggle("Contrast verbeteren", isOn: $enhance)
                    Toggle("Pagina's rechtzetten", isOn: $straighten)
                    Toggle("Open boek in twee pagina's splitsen", isOn: $splitBooks)
                } header: {
                    Text("Bewerken")
                } footer: {
                    Text("Splitsen werkt op liggende foto's. Zet het alleen aan als je een open boek scant.")
                }

                Section("Over") {
                    Text("Alles blijft op je iPhone. Pdf's vind je in de app Bestanden, onder Op mijn iPhone, ScanApp.")
                }
            }
            .navigationTitle("Instellingen")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Gereed") { dismiss() }
                }
            }
        }
    }
}
