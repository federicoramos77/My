import SwiftUI

/// Read-only window into the persona's generated past life. Settings -> About <name>.
/// Mirrors `MemoriesListView`'s row styling so the two transparency-into-the-persona
/// surfaces feel like siblings.
///
/// No edit affordances in v1 — backstory is set once at onboarding. The footer
/// makes the read-only nature explicit so users don't tap-search for an Edit
/// button that isn't there.
struct BackstoryView: View {
    @Environment(PersonaRepository.self) private var personaRepo

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            content
        }
        .navigationTitle(navTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private var navTitle: String {
        guard let name = personaRepo.persona?.displayName, !name.isEmpty else { return "About" }
        return "About \(name)"
    }

    @ViewBuilder
    private var content: some View {
        if let backstory = personaRepo.persona?.backstory {
            List {
                placeSection(backstory)
                familySection(backstory)
                socialSection(backstory)
                workSection(backstory)
                momentsSection(backstory)
                quirksSection(backstory)
                footerSection
            }
            .scrollContentBackground(.hidden)
        } else {
            // Defensive: SettingsSheet hides the entry point when backstory is
            // nil, but a snapshot listener could clear it after the user is
            // already on this screen.
            Text("No backstory yet.")
                .font(.callout)
                .foregroundStyle(Theme.Ink.textSecondary)
        }
    }

    private func placeSection(_ b: PersonaBackstory) -> some View {
        Section {
            field(label: "Born", value: formattedBirthday(b.birthday))
            field(label: "From", value: b.birthplace)
            field(label: "Lives in", value: b.currentCity)
        }
    }

    private func familySection(_ b: PersonaBackstory) -> some View {
        Section {
            field(label: "Mother", value: parentDisplay(b.family.mother))
            field(label: "Father", value: parentDisplay(b.family.father))
            if !b.family.siblings.isEmpty {
                bulletField(
                    label: "Siblings",
                    values: b.family.siblings.map(siblingDisplay)
                )
            }
            if !b.family.extended.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                field(label: "Extended", value: b.family.extended)
            }
        }
    }

    private func socialSection(_ b: PersonaBackstory) -> some View {
        Section {
            if !b.closeFriends.isEmpty {
                bulletField(
                    label: "Close friends",
                    values: b.closeFriends.map(closeFriendDisplay)
                )
            }
            if !b.currentRelationshipStatus.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                field(label: "Relationship", value: b.currentRelationshipStatus)
            }
        }
    }

    private func workSection(_ b: PersonaBackstory) -> some View {
        Section {
            field(label: "Education", value: b.education)
            field(label: "Work", value: b.career)
        }
    }

    private func momentsSection(_ b: PersonaBackstory) -> some View {
        Section {
            bulletField(label: "Formative moments", values: b.formativeMoments)
        }
    }

    private func quirksSection(_ b: PersonaBackstory) -> some View {
        Section {
            bulletField(label: "Quirks", values: b.quirks)
        }
    }

    private var footerSection: some View {
        Section {
            Text("This is what your persona knows about themself. Generated when they were created.")
                .font(.footnote)
                .foregroundStyle(Theme.Ink.textSecondary)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 14, trailing: 16))
        }
    }

    // MARK: - Row builders

    private func field(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.Ink.textSecondary)
            Text(value)
                .font(.callout)
                .foregroundStyle(Theme.Ink.textPrimary)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 2)
        .listRowBackground(Theme.Ink.card)
    }

    private func bulletField(label: String, values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.Ink.textSecondary)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(values, id: \.self) { value in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("·")
                            .foregroundStyle(Theme.Ink.textTertiary)
                        Text(value)
                            .foregroundStyle(Theme.Ink.textPrimary)
                    }
                    .font(.callout)
                }
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(Theme.Ink.card)
    }

    // MARK: - Helpers

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f
    }()

    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .long
        f.timeStyle = .none
        return f
    }()

    private func formattedBirthday(_ iso: String) -> String {
        guard let date = Self.isoFormatter.date(from: iso) else { return iso }
        return Self.displayFormatter.string(from: date)
    }

    private func parentDisplay(_ p: PersonaParent) -> String {
        var parts: [String] = []
        let trimmedName = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append(trimmedName.isEmpty ? "—" : trimmedName)
        let occupation = p.occupation.trimmingCharacters(in: .whitespacesAndNewlines)
        if !occupation.isEmpty { parts.append(occupation) }
        let relationship = p.relationship.trimmingCharacters(in: .whitespacesAndNewlines)
        if !relationship.isEmpty { parts.append(relationship) }
        let summary = parts.joined(separator: " · ")
        return p.alive ? summary : "\(summary) (passed away)"
    }

    private func siblingDisplay(_ s: PersonaSibling) -> String {
        let trimmedName = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedName.isEmpty ? "—" : trimmedName
        var pieces: [String] = ["\(name) (\(s.age))"]
        let relationship = s.relationship.trimmingCharacters(in: .whitespacesAndNewlines)
        if !relationship.isEmpty { pieces.append(relationship) }
        return pieces.joined(separator: " · ")
    }

    private func closeFriendDisplay(_ f: PersonaCloseFriend) -> String {
        let trimmedName = f.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmedName.isEmpty ? "—" : trimmedName
        let howMet = f.howMet.trimmingCharacters(in: .whitespacesAndNewlines)
        return howMet.isEmpty ? name : "\(name) — \(howMet)"
    }
}

#if DEBUG
#Preview("With backstory") {
    NavigationStack {
        BackstoryView()
    }
    .environment(PreviewSupport.personaRepo())
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Missing backstory") {
    var p = Persona.preview
    p.backstory = nil
    return NavigationStack {
        BackstoryView()
    }
    .environment(PreviewSupport.personaRepo(persona: p))
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
