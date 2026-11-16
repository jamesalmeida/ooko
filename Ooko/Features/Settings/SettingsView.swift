import AVFoundation
import GSVAbout
import PhotosUI
import SwiftUI
import UIKit

/// Parent Settings for the kid who is playing now. Switching kids here shows
/// that kid's settings.
struct SettingsView: View {
    @EnvironmentObject private var profiles: ProfileStore

    var body: some View {
        if let kid = profiles.current {
            KidSettingsForm(kidID: kid.id, settings: profiles.settings(for: kid.id))
                // A fresh form for each kid, reading their settings.
                .id(kid.id)
        }
    }
}

private struct KidSettingsForm: View {
    let kidID: UUID

    @AppStorage private var selectedTalkModelRaw: String
    @AppStorage private var selectedVoiceID: String
    @AppStorage private var storedTalkPrompt: String
    @EnvironmentObject private var conversationStore: ConversationStore
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var cloudSync: CloudSync
    @State private var mergeTarget: KidProfile?
    @State private var pairToCombine: ProfileStore.SameNameKids?
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var lastTalkProblem = TalkDiagnostics.last()
    /// Bumped after a permission answer so the rows re-read the system state.
    @State private var permissionRefresh = 0
    @State private var previewSpeaker = TalkReplySpeaker()
    @State private var talkPromptText = TalkPromptSettings.editablePrompt
    @State private var confirmResetPrompt = false
    @State private var takingPicture = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var pictureToCrop: PictureToCrop?
    @State private var addingKid = false
    @State private var confirmRemoveKid = false

    init(kidID: UUID, settings: UserDefaults) {
        self.kidID = kidID
        _selectedTalkModelRaw = AppStorage(
            wrappedValue: TalkModelSettings.Model.geminiLive.rawValue,
            TalkModelSettings.selectedModelKey,
            store: settings
        )
        _selectedVoiceID = AppStorage(wrappedValue: "", TalkVoiceSettings.selectedVoiceIDKey, store: settings)
        _storedTalkPrompt = AppStorage(wrappedValue: "", TalkPromptSettings.customPromptKey, store: settings)
    }

    private var kid: KidProfile? {
        profiles.profiles.first { $0.id == kidID }
    }

    private var kidName: String {
        kid?.trimmedName ?? ""
    }

    private var selectedTalkModel: TalkModelSettings.Model {
        TalkModelSettings.Model(rawValue: selectedTalkModelRaw) ?? .geminiLive
    }

    // Screens and questions hang off the whole form, once. On a `Section`
    // they would be applied to every row in it, and each row would try to
    // open its own copy.
    var body: some View {
        kidQuestions(kidScreens(form))
    }

    /// Crop a picture, take one, add a kid.
    private func kidScreens(_ content: some View) -> some View {
        content
            .onChange(of: pickedPhoto) { _, item in
                loadPickedPhoto(item)
            }
            .fullScreenCover(item: $pictureToCrop) { picked in
                AvatarCropView(image: picked.image) { cropped in
                    if let cropped { profiles.setPicture(cropped, for: kidID, source: picked.source) }
                    pictureToCrop = nil
                }
            }
            .fullScreenCover(isPresented: $takingPicture) {
                SelfieCameraView { image in
                    if let image { profiles.setPicture(image, for: kidID) }
                    takingPicture = false
                }
            }
            .fullScreenCover(isPresented: $addingKid) {
                ProfileCreationView(canCancel: true, answersWhoIsPlaying: false) { _ in
                    addingKid = false
                } onCancel: {
                    addingKid = false
                }
            }
    }

    /// "Are you sure?" for removing, merging and combining kids.
    private func kidQuestions(_ content: some View) -> some View {
        content
            .confirmationDialog(
                "Remove \(kid?.displayName ?? "this kid")?",
                isPresented: $confirmRemoveKid,
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    profiles.delete(kidID)
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(cloudSync.isEnabled
                    ? "Their photos, drawings, conversations and settings are deleted from this device, from iCloud and from your other devices. This can’t be undone."
                    : "Their photos, drawings, conversations and settings are deleted from this device. This can’t be undone.")
            }
            .confirmationDialog(
                "Merge \(kid?.displayName ?? "this kid") into \(mergeTarget?.displayName ?? "")?",
                isPresented: Binding(
                    get: { mergeTarget != nil },
                    set: { if !$0 { mergeTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Merge", role: .destructive) {
                    if let target = mergeTarget {
                        profiles.merge(kidID, into: target.id)
                    }
                    mergeTarget = nil
                }
                Button("Cancel", role: .cancel) { mergeTarget = nil }
            } message: {
                Text("\(mergeTarget?.displayName ?? "") keeps their name, picture and settings and gets all of \(kid?.displayName ?? "this kid")’s photos, drawings and conversations. This can’t be undone.")
            }
            .confirmationDialog(
                "Combine the two kids named \(pairToCombine?.keeps.displayName ?? "")?",
                isPresented: Binding(
                    get: { pairToCombine != nil },
                    set: { if !$0 { pairToCombine = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Combine", role: .destructive) {
                    if let pair = pairToCombine { profiles.combine(pair) }
                    pairToCombine = nil
                }
                Button("Cancel", role: .cancel) { pairToCombine = nil }
            } message: {
                Text("One kid keeps everything from both. The name, age, picture and settings come from the one made first. This can’t be undone.")
            }
    }

    private var form: some View {
        Form {
            // First: whose settings these are. Everything under it is that kid's.
            kidsSection
            sameNameSection
            kidSection
            kidActionsSection
            iCloudSection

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

                if let provider = selectedTalkModel.liveProvider {
                    TalkAPIKeyRows(provider: provider)
                        .id(provider.keyName)
                }
            } header: {
                Text("Talk model for \(kid?.displayName ?? "this kid")")
            } footer: {
                Text("Kids always hold to talk. Re-enter Talk after changing the model. An API key you paste here is kept in this phone’s Keychain. It is not built into the app.")
            }

            talkAccessSection

            Section {
                NavigationLink {
                    ConversationsView()
                } label: {
                    LabeledContent("Conversations", value: conversationCountLabel)
                }
            } header: {
                Text("What your child and Ooko talked about")
            } footer: {
                Text("Saved on this phone as text for \(ConversationStore.retentionDays) days. No audio is kept and nothing here is sent anywhere.")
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
                DisclosureGroup("Safety rules (always on)") {
                    Text(TalkPromptSettings.safetyRules)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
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

                    Text("Used for Apple Intelligence replies. To get a better voice, open the Settings app → Accessibility → Read & Speak → Voices and download a Premium or Enhanced voice. Then come back here and choose it. End Guided Access first.")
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
            lastTalkProblem = TalkDiagnostics.last()
        }
        .onChange(of: selectedTalkModelRaw) { _, _ in
            // The on-device model also needs Speech Recognition. Ask now, while a parent is here.
            requestTalkAccess()
        }
        .onChange(of: talkPromptText) { _, newValue in
            TalkPromptSettings.saveEditablePrompt(newValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshVoices()
            permissionRefresh += 1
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
            + "Child name and age are added automatically, then the safety rules, which can’t be edited. Re-enter Talk after editing so the voice picks up changes."
    }

    private var conversationCountLabel: String {
        guard conversationStore.isHistoryEnabled else { return "Off" }
        let count = conversationStore.conversations.count
        return count == 0 ? "None yet" : "\(count)"
    }

    // MARK: - Kids

    /// The kid playing now: picture, name and age.
    @ViewBuilder
    private var kidSection: some View {
        if let kid {
            Section {
                VStack(spacing: 8) {
                    if kid.hasPicture {
                        // Tap the picture to move and zoom it again.
                        Button {
                            cropPictureAgain(for: kid.id)
                        } label: {
                            KidAvatarView(profile: kid, picture: profiles.pictures[kid.id], size: 96)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Move and zoom \(kid.displayName)’s picture")

                        Text("Tap the picture to move and zoom it")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        KidAvatarView(profile: kid, picture: nil, size: 96)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)

                TextField("Name", text: Binding(
                    get: { kid.name },
                    set: { profiles.rename(kid.id, to: $0) }
                ))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()

                if let birthday = kid.birthdayDate() {
                    DatePicker(
                        "Birthday",
                        selection: Binding(
                            get: { birthday },
                            set: { profiles.setBirthday(kid.id, to: $0) }
                        ),
                        in: Self.birthdayRange,
                        displayedComponents: .date
                    )
                    LabeledContent("Age", value: kid.ageDescription())
                    Button("Remove birthday", role: .destructive) {
                        profiles.setBirthday(kid.id, to: nil)
                    }
                } else {
                    Picker("Age", selection: Binding(
                        get: { kid.resolvedAge },
                        set: { profiles.setAge(kid.id, to: $0) }
                    )) {
                        ForEach(Array(KidProfile.ageRange), id: \.self) { age in
                            Text("\(age)").tag(age)
                        }
                    }
                    .pickerStyle(.menu)

                    Button {
                        // Start from a birthday that matches the age chosen.
                        let guess = Calendar.current.date(byAdding: .year, value: -kid.resolvedAge, to: .now) ?? .now
                        profiles.setBirthday(kid.id, to: guess)
                    } label: {
                        Label("Add birthday", systemImage: "birthday.cake")
                    }
                }

                if SelfieCameraView.isAvailable {
                    Button {
                        takingPicture = true
                    } label: {
                        Label("Take a picture", systemImage: "camera")
                    }
                }

                // The system photo picker: Ooko gets only the picture you
                // choose, and never asks for access to your photos.
                PhotosPicker(selection: $pickedPhoto, matching: .images) {
                    Label("Choose from Photos", systemImage: "photo.on.rectangle")
                }

                if kid.hasPicture {
                    Button("Remove picture", role: .destructive) {
                        profiles.setPicture(nil, for: kid.id)
                    }
                }

                LabeledContent("Color") {
                    HStack(spacing: 10) {
                        ForEach(0..<KidProfile.colorCount, id: \.self) { index in
                            let selected = kid.colorIndex == index
                            Button {
                                profiles.setColor(kid.id, to: index)
                            } label: {
                                Circle()
                                    .fill(KidAvatarColors(index: index).fill)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if selected {
                                            Circle().stroke(Color.primary, lineWidth: 2.5).padding(-4)
                                        }
                                    }
                                    .contentShape(Circle().inset(by: -6))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(KidAvatarColors.name(index))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Toggle("Lock \(kid.displayName)’s profile", isOn: Binding(
                    get: { profiles.isLocked(kid.id) },
                    set: { profiles.setLocked(kid.id, $0) }
                ))
            } header: {
                Text("Kid")
            } footer: {
                Text("Ooko uses this name and age when talking. With a birthday, Ooko knows their age to the month and when their birthday is near; Ooko is told the age, never the date. \(kid.displayName) can change their own name, picture and color with the pencil on “Who’s playing?”, unless you lock the profile.")
            }
        }
    }

    /// Every kid, at the top of Settings. Tap one to see and change their
    /// settings: it sets whose settings the rest of the screen shows.
    private var kidsSection: some View {
        Section {
            ForEach(profiles.profiles) { profile in
                Button {
                    // Settings may be open over "Who's playing?" at launch:
                    // looking at another kid's settings doesn't pick who plays.
                    profiles.select(profile.id, answersWhoIsPlaying: false)
                } label: {
                    HStack(spacing: 12) {
                        KidAvatarView(profile: profile, picture: profiles.pictures[profile.id], size: 40)
                        Text(profile.displayName)
                            .foregroundStyle(.primary)
                        Spacer()
                        if profile.id == kidID {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .accessibilityAddTraits(profile.id == kidID ? .isSelected : [])
            }

            Button {
                addingKid = true
            } label: {
                Label("Add a kid", systemImage: "plus")
            }
        } header: {
            Text("Whose settings")
        } footer: {
            Text(profiles.profiles.count > 1
                ? "For grown-ups. Everything below is for \(kid?.displayName ?? "this kid"): each kid has their own settings, photos, drawings and conversations."
                : "For grown-ups. Add a kid and Ooko asks who’s playing each time it opens.")
        }
    }

    /// Merge the kid whose settings these are into another, or remove them.
    @ViewBuilder
    private var kidActionsSection: some View {
        if profiles.profiles.count > 1, let kid {
            Section {
                // The same kid set up twice, on two devices, under two names.
                Menu("Merge \(kid.displayName) into…") {
                    ForEach(profiles.profiles.filter { $0.id != kidID }) { other in
                        Button(other.displayName) {
                            mergeTarget = other
                        }
                    }
                }

                Button("Remove \(kid.displayName)…", role: .destructive) {
                    confirmRemoveKid = true
                }
            }
        }
    }

    /// Two kids with the same name, usually one kid made on two devices.
    /// A parent decides; nothing is combined without this.
    @ViewBuilder
    private var sameNameSection: some View {
        let pairs = profiles.sameNameKids
        if !pairs.isEmpty {
            Section {
                ForEach(pairs) { pair in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            KidAvatarView(profile: pair.keeps, picture: profiles.pictures[pair.keeps.id], size: 40)
                            KidAvatarView(profile: pair.joins, picture: profiles.pictures[pair.joins.id], size: 40)
                            Text("Two kids are named \(pair.keeps.displayName)")
                                .font(.headline)
                        }
                        Text("If they are the same kid, combine them: \(pair.keeps.displayName) keeps the photos, drawings and conversations from both.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                    Button("Combine them…") {
                        pairToCombine = pair
                    }
                    Button("They’re different kids") {
                        profiles.keepSeparate(pair)
                    }
                }
            } header: {
                Text("Same kid on two devices?")
            }
        }
    }

    /// Sync between this family's devices, through their own iCloud.
    private var iCloudSection: some View {
        Section {
            Toggle("Sync with iCloud", isOn: Binding(
                get: { cloudSync.isEnabled },
                set: { cloudSync.setEnabled($0) }
            ))

            if cloudSync.isEnabled {
                LabeledContent("Status", value: syncStatusLabel)
            }
        } header: {
            Text("iCloud")
        } footer: {
            Text("Keeps every kid’s name, picture, settings, photos, drawings and conversations the same on all devices signed in to your iCloud account, in your own private iCloud storage. Turn it on on each device. If two devices each have a kid with the same name, Settings asks before combining them. API keys stay on each device. Off: nothing leaves this device.")
        }
    }

    private var syncStatusLabel: String {
        switch cloudSync.status {
        case .off: "Off"
        case .starting: "Starting…"
        case .noAccount: "Sign in to iCloud in the Settings app"
        case .syncing: "Syncing…"
        case .upToDate(let date): "Up to date, \(date.formatted(date: .omitted, time: .shortened))"
        case .problem(let message): message
        }
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            defer { pickedPhoto = nil }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data)
            else { return }
            // A parent moves and zooms it into the circle before it is saved.
            pictureToCrop = PictureToCrop(image: image, source: .croppedFrom(image))
        }
    }

    /// Opens the crop screen on the picture as it was before it was cropped.
    /// A picture that came from another device only has its cropped circle
    /// here: that is kept, so cropping it again never loses more of it.
    private func cropPictureAgain(for id: UUID) {
        guard let image = profiles.pictureToCropAgain(for: id) else { return }
        pictureToCrop = PictureToCrop(
            image: image,
            source: profiles.hasUncroppedPicture(for: id) ? .sameAsBefore : .croppedFrom(image)
        )
    }

    /// Back to a baby born today; no further than an 18-year-old.
    private static var birthdayRange: ClosedRange<Date> {
        let earliest = Calendar.current.date(byAdding: .year, value: -18, to: .now) ?? .distantPast
        return earliest...Date.now
    }

    /// Microphone (and Speech Recognition for the on-device model), plus the
    /// last reason Talk couldn't work. Kids never see these details.
    @ViewBuilder
    private var talkAccessSection: some View {
        let engine = selectedTalkModel.engine
        // Re-evaluated when `permissionRefresh` changes.
        let _ = permissionRefresh
        let granted = TalkPermissions.isGranted(for: engine)
        let canAsk = TalkPermissions.microphoneNotAskedYet
            || (engine == .appleIntelligence && TalkPermissions.speechNotAskedYet)

        Section {
            if granted {
                Label("Ooko can use the microphone", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if canAsk {
                Button {
                    requestTalkAccess()
                } label: {
                    Label("Allow microphone", systemImage: "mic.fill")
                }
            } else {
                Label("The microphone is off for Ooko", systemImage: "mic.slash.fill")
                    .foregroundStyle(.orange)
                Button("Open Ooko in the Settings app") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }

            if let lastTalkProblem {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last problem: \(lastTalkProblem.detail)")
                        .font(.footnote)
                    Text(lastTalkProblem.date.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Clear") {
                    TalkDiagnostics.clear()
                    self.lastTalkProblem = nil
                }
                .font(.footnote)
            }
        } header: {
            Text("Talk access")
        } footer: {
            Text("Ooko only asks here and in setup, never while your child is talking. When Talk can’t work, your child sees “\(TalkDiagnostics.kidMessage). \(TalkDiagnostics.kidHint).” and the reason shows here.")
        }
    }

    private func requestTalkAccess() {
        let engine = selectedTalkModel.engine
        Task { @MainActor in
            await TalkPermissions.request(for: engine)
            permissionRefresh += 1
        }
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
}

/// Paste, see, or remove the cloud voice API key for one provider. The key
/// lives in this phone's Keychain (`TalkAPIKeyStore`), never in the app binary.
private struct TalkAPIKeyRows: View {
    let provider: TalkModelSettings.LiveProvider

    @State private var draft = ""
    @State private var hasSavedKey = false
    @State private var saveFailed = false

    private let store = TalkAPIKeyStore.shared

    var body: some View {
        Group {
            if hasSavedKey {
                Label("\(provider.displayName) API key saved on this phone", systemImage: "key.fill")
                    .foregroundStyle(.green)
                Button("Remove key", role: .destructive) {
                    store.remove(for: provider)
                    refresh()
                }
            } else {
                if store.isUsingDeveloperKey(for: provider) {
                    Label("Using the developer key from .env.local (Debug build only)", systemImage: "hammer")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Label("No \(provider.displayName) API key yet. Talk can’t use this model without one.", systemImage: "key.slash")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                SecureField("Paste \(provider.displayName) API key", text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button("Save key") {
                    saveFailed = !store.save(draft, for: provider)
                    draft = ""
                    refresh()
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if saveFailed {
                    Text("Couldn’t save the key. Try again.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        hasSavedKey = store.savedKey(for: provider) != nil
    }
}

/// A picture a parent chose from Photos, waiting to be cropped.
private struct PictureToCrop: Identifiable {
    let id = UUID()
    let image: UIImage
    /// Which uncropped picture to keep when the crop is saved.
    let source: ProfileStore.PictureSource
}
