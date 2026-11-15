import SwiftUI

/// Parent screen: what the child and Ooko talked about, read from
/// `ConversationStore`. Reached from Settings, so it sits behind the parent gate.
struct ConversationsView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var query = ""
    @State private var confirmDeleteAll = false
    @State private var offerDeleteAfterTurningOff = false

    var body: some View {
        List {
            Section {
                Toggle("Save conversations", isOn: historyBinding)
            } footer: {
                Text("Saved on this phone as text, for \(ConversationStore.retentionDays) days. No audio is kept. Turn this off and nothing is written.")
            }

            if days.isEmpty {
                Section {
                    ContentUnavailableView(
                        emptyTitle,
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(emptyDetail)
                    )
                }
            } else {
                ForEach(days) { day in
                    Section {
                        ForEach(day.conversations) { conversation in
                            NavigationLink {
                                ConversationDetailView(conversationID: conversation.id)
                            } label: {
                                ConversationRow(conversation: conversation)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                store.delete(day.conversations[index])
                            }
                        }
                    } header: {
                        Text(day.title)
                    } footer: {
                        Text(day.summary)
                    }
                }
            }
        }
        .navigationTitle("Conversations")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search what was said")
        .toolbar {
            if !store.conversations.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Delete All", role: .destructive) {
                        confirmDeleteAll = true
                    }
                }
            }
        }
        .confirmationDialog(
            "Delete every saved conversation?",
            isPresented: $confirmDeleteAll,
            titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive) { store.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can’t be undone.")
        }
        .confirmationDialog(
            "Saving is off",
            isPresented: $offerDeleteAfterTurningOff,
            titleVisibility: .visible
        ) {
            Button("Delete Saved Conversations", role: .destructive) { store.deleteAll() }
            Button("Keep Them", role: .cancel) {}
        } message: {
            Text("New conversations won’t be saved. Delete the ones already saved too?")
        }
        .onAppear { store.purgeExpired() }
    }

    private var historyBinding: Binding<Bool> {
        Binding(
            get: { store.isHistoryEnabled },
            set: { enabled in
                store.setHistoryEnabled(enabled)
                if !enabled, !store.conversations.isEmpty {
                    offerDeleteAfterTurningOff = true
                }
            }
        )
    }

    private var days: [ConversationDay] {
        ConversationDay.group(store.conversations.filter { $0.matches(query) })
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var emptyTitle: String {
        isSearching ? "Nothing found" : "No conversations yet"
    }

    private var emptyDetail: String {
        if isSearching { return "No saved conversation has those words." }
        return store.isHistoryEnabled
            ? "When your child talks with Ooko, what they both said shows up here."
            : "Saving is off."
    }
}

/// One calendar day of conversations, newest day first.
struct ConversationDay: Identifiable, Equatable {
    let day: Date
    let conversations: [TalkConversation]

    var id: Date { day }

    var title: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .complete, time: .omitted)
    }

    /// "3 chats, 12 minutes"
    var summary: String {
        let count = conversations.count
        let minutes = Int((conversations.reduce(0) { $0 + $1.duration } / 60).rounded())
        let chats = count == 1 ? "1 chat" : "\(count) chats"
        let time = minutes < 1 ? "under a minute" : (minutes == 1 ? "1 minute" : "\(minutes) minutes")
        return "\(chats), \(time)"
    }

    static func group(
        _ conversations: [TalkConversation],
        calendar: Calendar = .current
    ) -> [ConversationDay] {
        Dictionary(grouping: conversations) { calendar.startOfDay(for: $0.startedAt) }
            .map { day, items in
                ConversationDay(day: day, conversations: items.sorted { $0.startedAt > $1.startedAt })
            }
            .sorted { $0.day > $1.day }
    }
}

private struct ConversationRow: View {
    let conversation: TalkConversation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(conversation.startedAt.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.weight(.semibold))
                if conversation.turns.contains(where: { $0.speaker == .note }) {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Has a note")
                }
                Spacer()
                Text(conversation.modelTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(conversation.preview)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 2)
    }
}

/// One conversation as a chat: the child on the right, Ooko on the left, and
/// notes for the parent in the middle.
struct ConversationDetailView: View {
    let conversationID: UUID

    @EnvironmentObject private var store: ConversationStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(KidProfile.nameKey) private var kidName = ""
    @State private var confirmDelete = false

    private var conversation: TalkConversation? {
        store.conversations.first { $0.id == conversationID }
    }

    var body: some View {
        ScrollView {
            if let conversation {
                LazyVStack(spacing: 10) {
                    Text("\(conversation.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(conversation.modelTitle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)

                    ForEach(conversation.turns) { turn in
                        TurnBubble(turn: turn, childName: childName)
                    }
                }
                .padding(16)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Conversation")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Delete", role: .destructive) { confirmDelete = true }
            }
        }
        .confirmationDialog(
            "Delete this conversation?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let conversation { store.delete(conversation) }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var childName: String {
        let name = kidName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Your child" : name
    }
}

private struct TurnBubble: View {
    let turn: TalkTurn
    let childName: String

    var body: some View {
        switch turn.speaker {
        case .child:
            bubble(
                speaker: childName,
                alignment: .trailing,
                fill: Color.accentColor.opacity(0.16)
            )
        case .ooko:
            bubble(
                speaker: "Ooko",
                alignment: .leading,
                fill: Color(.secondarySystemGroupedBackground)
            )
        case .note:
            Label(turn.text, systemImage: "exclamationmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 4)
                .textSelection(.enabled)
        }
    }

    private func bubble(speaker: String, alignment: HorizontalAlignment, fill: Color) -> some View {
        let frameAlignment: Alignment = alignment == .trailing ? .trailing : .leading
        return VStack(alignment: alignment, spacing: 3) {
            Text(speaker)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(turn.text)
                .font(.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(fill, in: RoundedRectangle(cornerRadius: 16))
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: frameAlignment)
        .padding(alignment == .trailing ? .leading : .trailing, 40)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(speaker) said: \(turn.text)")
    }
}
