import AVFoundation
import GSVAbout
import SwiftUI
import UIKit

struct SettingsView: View {
    @AppStorage(KidProfile.nameKey) private var kidName = ""
    @AppStorage(KidProfile.ageKey) private var kidAge = KidProfile.defaultAge
    @AppStorage(TalkModelSettings.selectedModelKey) private var selectedTalkModelRaw = TalkModelSettings.Model.geminiLive.rawValue
    @AppStorage(TalkVoiceSettings.selectedVoiceIDKey) private var selectedVoiceID = ""
    @AppStorage(TalkPromptSettings.customPromptKey) private var storedTalkPrompt = ""
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var showingVoiceHelp = false
    @State private var previewSpeaker = TalkReplySpeaker()
    @State private var talkPromptText = TalkPromptSettings.editablePrompt
    @State private var confirmResetPrompt = false

    private var selectedTalkModel: TalkModelSettings.Model {
        TalkModelSettings.Model(rawValue: selectedTalkModelRaw) ?? .geminiLive
    }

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

            Section {
                Picker("Model", selection: $selectedTalkModelRaw) {
                    ForEach(TalkModelSettings.Model.allCases) { model in
                        Text(model.title).tag(model.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Text(selectedTalkModel.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if let provider = selectedTalkModel.liveProvider, !provider.hasAPIKey {
                    Label(
                        "No \(provider.keyName) in this build. Add it to .env.local and rebuild.",
                        systemImage: "key.slash"
                    )
                    .font(.footnote)
                    .foregroundStyle(.orange)
                }
            } header: {
                Text("Talk model")
            } footer: {
                Text("Kids always hold to talk. Re-enter Talk after changing the model.")
            }

            Section {
                TextEditor(text: $talkPromptText)
                    .font(.body.monospaced())
                    .frame(minHeight: 220)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)

                if isUsingCustomTalkPrompt {
                    Button("Reset to original prompt", role: .destructive) {
                        confirmResetPrompt = true
                    }
                }
            } header: {
                Text("Talk prompt")
            } footer: {
                Text(talkPromptFooter)
            }

            if selectedTalkModel.engine == .appleIntelligence {
                Section("Talk voice") {
                    Picker("Voice", selection: $selectedVoiceID) {
                        Text("Automatic (best available)").tag("")
                        ForEach(voices, id: \.identifier) { voice in
                            Text(TalkVoiceSettings.displayName(for: voice)).tag(voice.identifier)
                        }
                    }

                    Button("Preview voice") {
                        previewSelectedVoice()
                    }

                    Button {
                        openSpokenContentSettings()
                    } label: {
                        Label("Download more voices…", systemImage: "arrow.down.circle")
                    }

                    Text("Used for Apple Intelligence replies. Download Premium or Enhanced voices in Accessibility → Read & Speak → Voices, then return here and choose it. Exit Guided Access first if Settings won’t open.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Text("Letter guides and kid text use Intern, a fully rounded version of Inter. Intern is by Luke. Inter is by Rasmus Andersson. Both are under the SIL Open Font License 1.1, bundled with this app as OFL.txt.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Acknowledgements")
            }

            GSVBuildSection()
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshVoices()
            talkPromptText = TalkPromptSettings.editablePrompt
        }
        .onChange(of: talkPromptText) { _, newValue in
            TalkPromptSettings.saveEditablePrompt(newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshVoices()
        }
        .alert("Couldn’t open Settings", isPresented: $showingVoiceHelp) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Exit Guided Access if it’s on, then open the Settings app → Accessibility → Read & Speak → Voices. Download a Premium or Enhanced voice, come back to Ooko, and choose it above.")
        }
        .confirmationDialog(
            "Reset Talk prompt?",
            isPresented: $confirmResetPrompt,
            titleVisibility: .visible
        ) {
            Button("Reset to original", role: .destructive) {
                TalkPromptSettings.resetToDefault()
                storedTalkPrompt = ""
                talkPromptText = TalkPromptSettings.defaultStylePrompt
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces your edits with the built-in Ooko prompt. Name and age lines stay automatic.")
        }
    }

    private var isUsingCustomTalkPrompt: Bool {
        !storedTalkPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var talkPromptFooter: String {
        let customized = isUsingCustomTalkPrompt
            ? "Custom prompt saved. "
            : "Editing this changes how Ooko talks. "
        return customized
            + "Child name and age are added automatically below this text. Re-enter Talk after editing so Gemini Live picks up changes."
    }

    private func refreshVoices() {
        voices = TalkVoiceSettings.availableVoices()
        // If a previously selected voice was removed, fall back to automatic.
        if !selectedVoiceID.isEmpty,
           !voices.contains(where: { $0.identifier == selectedVoiceID }) {
            selectedVoiceID = ""
        }
    }

    private func previewSelectedVoice() {
        previewSpeaker.stop()
        let name = kidName.trimmingCharacters(in: .whitespacesAndNewlines)
        let sample = name.isEmpty
            ? "Hi! I’m Ooko. Nice to talk with you."
            : "Hi \(name)! I’m Ooko. Nice to talk with you."
        previewSpeaker.speak(sample)
    }

    /// Try iOS settings-navigation URLs directly. `canOpenURL` often lies for
    /// this scheme even when `open` works, so we don’t gate on it.
    private func openSpokenContentSettings() {
        let candidates = [
            "settings-navigation://com.apple.Settings.Accessibility/SPEECH_TITLE",
            "settings-navigation://com.apple.Settings.Accessibility/LIVE_SPEECH_TITLE",
            "settings-navigation://com.apple.Settings.Accessibility",
            "App-prefs:root=ACCESSIBILITY&path=SPEECH_TITLE",
            "prefs:root=ACCESSIBILITY&path=SPEECH_TITLE",
        ].compactMap(URL.init(string:))

        openFirstWorkingURL(candidates, index: 0)
    }

    private func openFirstWorkingURL(_ urls: [URL], index: Int) {
        guard index < urls.count else {
            showingVoiceHelp = true
            return
        }
        UIApplication.shared.open(urls[index], options: [:]) { success in
            DispatchQueue.main.async {
                if success {
                    return
                }
                openFirstWorkingURL(urls, index: index + 1)
            }
        }
    }
}
