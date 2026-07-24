import GSVAbout
import SwiftUI
import UIKit

struct SettingsView: View {
    @AppStorage(KidProfile.nameKey) private var kidName = ""
    @AppStorage(KidProfile.ageKey) private var kidAge = KidProfile.defaultAge
    @Environment(\.openURL) private var openURL
    @State private var showingVoiceHelp = false

    var body: some View {
        Form {
            Section {
                Text("Build info and release notes for parents. Kids usually stay in Guided Access on the home screen.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Child") {
                TextField("Name", text: $kidName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()

                Picker("Age", selection: $kidAge) {
                    ForEach(Array(KidProfile.ageRange), id: \.self) { age in
                        Text("\(age)").tag(age)
                    }
                }
                .pickerStyle(.menu)

                Text("Ooko uses this name and age when talking.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Talk voice") {
                Button {
                    openSpokenContentSettings()
                } label: {
                    Label("Download clearer voices", systemImage: "speaker.wave.2.fill")
                }

                Text("Opens Accessibility → Read & Speak. Download an Enhanced or Premium voice for Ooko’s replies. Exit Guided Access first if the phone is locked to Ooko.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            GSVBuildSection()
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Open Settings", isPresented: $showingVoiceHelp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("In the Settings app, go to Accessibility → Read & Speak → Voices, then download an Enhanced or Premium voice.")
        }
    }

    /// iOS 26 settings-navigation deep link into Accessibility → Read & Speak
    /// (Spoken Content), where parents download Enhanced / Premium voices.
    private func openSpokenContentSettings() {
        let candidates = [
            URL(string: "settings-navigation://com.apple.Settings.Accessibility/SPEECH_TITLE"),
            URL(string: "settings-navigation://com.apple.Settings.Accessibility"),
        ].compactMap { $0 }

        for url in candidates where UIApplication.shared.canOpenURL(url) {
            openURL(url)
            return
        }

        // Fallback when the scheme isn’t available (or Guided Access blocks it).
        showingVoiceHelp = true
    }
}
