import GSVAbout
import SwiftUI

struct SettingsView: View {
    @AppStorage(KidProfile.nameKey) private var kidName = ""
    @AppStorage(KidProfile.ageKey) private var kidAge = KidProfile.defaultAge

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

            GSVBuildSection()
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
