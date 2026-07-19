import GSVAbout
import SwiftUI

struct SettingsView: View {
    var body: some View {
        Form {
            Section {
                Text("Build info and release notes for parents. Kids usually stay in Guided Access on the home screen.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            GSVBuildSection()
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
