import SwiftUI

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette
    @Environment(StoreKitService.self) private var storeKit
    @Environment(AuthService.self) private var auth

    var onCreatePersona: () -> Void = {}

    @State private var showPaywall = false
    @State private var isCheckingAccess = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.Ink.surface.ignoresSafeArea()
                List {
                    Section {
                        if let persona = personaRepo.persona {
                            HStack(spacing: 14) {
                                PersonaImage(
                                    kind: .headshot,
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

                        Button {
                            showPaywall = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 24)
                                Text("Premium")
                                    .foregroundStyle(Theme.Ink.textPrimary)
                                Spacer()
                                if storeKit.isSubscribed {
                                    Text("Active")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(palette.accentSoft, in: Capsule())
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.Ink.textTertiary)
                            }
                        }
                        .listRowBackground(Theme.Ink.card)

                        Button {
                            Task { await handleCreateTapped() }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "person.crop.circle.badge.plus")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 24)
                                Text("Create your own")
                                    .foregroundStyle(Theme.Ink.textPrimary)
                                Spacer()
                                if isCheckingAccess {
                                    ProgressView().tint(Theme.Ink.textTertiary)
                                } else {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Theme.Ink.textTertiary)
                                }
                            }
                        }
                        .disabled(isCheckingAccess)
                        .listRowBackground(Theme.Ink.card)

                        NavigationLink {
                            PersonaPhotosView()
                        } label: {
                            settingsRow(icon: "photo.on.rectangle", label: "Photos")
                        }
                        .listRowBackground(Theme.Ink.card)
                        
                        NavigationLink {
                            NotificationsView()
                        } label: {
                            settingsRow(icon: "bell", label: "Notifications")
                        }
                        .listRowBackground(Theme.Ink.card)
                        
                        NavigationLink {
                            MemoriesListView()
                        } label: {
                            settingsRow(icon: "brain.head.profile", label: "Memories")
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
                        
#if DEBUG
                        if let persona = personaRepo.persona, persona.backstory != nil {
                            NavigationLink {
                                BackstoryView()
                            } label: {
                                settingsRow(
                                    icon: "person.text.rectangle",
                                    label: "About \(persona.displayName) (DEBUG)"
                                )
                            }
                            .listRowBackground(Theme.Ink.card)
                        }
                        
                        NavigationLink {
                            PersonaSelfFactsDebugView()
                        } label: {
                            settingsRow(
                                icon: "wrench.and.screwdriver",
                                label: "Persona self-facts (DEBUG)"
                            )
                        }
                        .listRowBackground(Theme.Ink.card)
#endif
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
                    } footer: {
                        Text("Creating someone new replaces your current persona and clears your conversation with them.")
                            .font(.footnote)
                            .foregroundStyle(Theme.Ink.textSecondary)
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
            .sheet(isPresented: $showPaywall) {
                PaywallView()
                    .preferredColorScheme(.dark)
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
    
    private func handleCreateTapped() async {
        guard !isCheckingAccess else { return }
        isCheckingAccess = true
        defer { isCheckingAccess = false }

        let uid = auth.currentUid
        let serverCount: Int
        if let uid {
            serverCount = (try? await PersonaCreationLedger.personasCreated(uid: uid)) ?? 0
        } else {
            serverCount = 0
        }

        let access = resolveCreatePersonaAccess(
            personasCreated: serverCount,
            didConsumeFreeCreateLocally: PersonaCreationLedger.didConsumeFreeCreate,
            isSubscribed: storeKit.isSubscribed
        )

        switch access {
        case .freeAllowed, .premiumAllowed:
            dismiss()
            onCreatePersona()
        case .paywall:
            showPaywall = true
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

#if DEBUG
#Preview("With backstory") {
    SettingsSheet()
        .environment(PreviewSupport.personaRepo())
        .environment(PreviewSupport.memoryRepo(seed: Memory.previewSet))
        .environment(PreviewSupport.personaSelfFactRepo(seed: PersonaSelfFact.previewSet))
        .environment(Palette())
        .environment(StoreKitService())
        .environment(AuthService.preview())
        .preferredColorScheme(.dark)
}

#Preview("No backstory") {
    var p = Persona.preview
    p.backstory = nil
    return SettingsSheet()
        .environment(PreviewSupport.personaRepo(persona: p))
        .environment(PreviewSupport.memoryRepo())
        .environment(PreviewSupport.personaSelfFactRepo())
        .environment(Palette())
        .environment(StoreKitService())
        .environment(AuthService.preview())
        .preferredColorScheme(.dark)
}

#Preview("Loading persona") {
    SettingsSheet()
        .environment(PreviewSupport.personaRepo(persona: nil))
        .environment(PreviewSupport.memoryRepo())
        .environment(PreviewSupport.personaSelfFactRepo())
        .environment(Palette())
        .environment(StoreKitService())
        .environment(AuthService.preview())
        .preferredColorScheme(.dark)
}
#endif
