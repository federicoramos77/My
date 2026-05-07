import SwiftUI

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Ink.surface.ignoresSafeArea()
                List {
                    Section {
                        if let persona = personaRepo.persona {
                            HStack(spacing: 14) {
                                PersonaImage(
                                    url: persona.headshotURL,
                                    storagePath: persona.headshotStoragePath,
                                    displayName: persona.displayName,
                                    size: 56
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(persona.displayName)
                                        .font(Theme.Typography.serifItalic(size: 22))
                                        .foregroundStyle(Theme.Ink.textPrimary)
                                    Text("\(persona.relationship.label) · \(persona.textingStyle.label)")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.Ink.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                            .listRowBackground(Theme.Ink.card)
                        }
                    }

                    Section {
                        NavigationLink {
                            EditPersonaView()
                        } label: {
                            settingsRow(icon: "person.crop.circle", label: "Edit persona")
                        }
                        .listRowBackground(Theme.Ink.card)

                        NavigationLink {
                            HuePickerView()
                        } label: {
                            settingsRow(icon: "paintpalette", label: "Palette", trailing: huePreview)
                        }
                        .listRowBackground(Theme.Ink.card)

                        NavigationLink {
                            AboutView()
                        } label: {
                            settingsRow(icon: "info.circle", label: "About")
                        }
                        .listRowBackground(Theme.Ink.card)

                        NavigationLink {
                            PrivacyView()
                        } label: {
                            settingsRow(icon: "lock.shield", label: "Privacy")
                        }
                        .listRowBackground(Theme.Ink.card)
                    }

                    Section {
                        NavigationLink {
                            DeleteDataView()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "trash")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.red)
                                    .frame(width: 24)
                                Text("Delete all data")
                                    .foregroundStyle(.red)
                            }
                        }
                        .listRowBackground(Theme.Ink.card)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.accent)
                }
            }
        }
    }

    @ViewBuilder
    private func settingsRow(icon: String, label: String, trailing: AnyView? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(palette.accent)
                .frame(width: 24)
            Text(label)
                .foregroundStyle(Theme.Ink.textPrimary)
            Spacer()
            if let trailing { trailing }
        }
    }

    private var huePreview: AnyView {
        AnyView(
            Circle()
                .fill(palette.accent)
                .frame(width: 18, height: 18)
                .overlay(Circle().stroke(Theme.Ink.separatorStrong, lineWidth: 0.5))
        )
    }
}
