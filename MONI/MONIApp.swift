import SwiftUI
import MoniCore

@main
@MainActor
struct MONIApp: App {
    @StateObject private var store = MoniStore()
    @Environment(\.scenePhase) private var phase

    private var theme: ColorScheme? {
        switch store.profile.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let failure = store.loadFailure {
                    RecoveryView(message: failure)
                } else if store.locked {
                    VStack(spacing: 24) {
                        BrandMark(width: 174)
                        Text("MONI está bloqueada").font(.title2.bold())
                        PrimaryButton("Desbloquear", icon: "faceid") { Task { await store.unlock() } }
                            .disabled(store.authenticating)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Moni.paper.ignoresSafeArea())
                } else if store.profile.onboarded {
                    MainTabs()
                } else {
                    WelcomeView()
                }
            }
            .overlay {
                if store.obscured {
                    Moni.paper.ignoresSafeArea()
                        .overlay { BrandMark(width: 160) }
                        .accessibilityHidden(true)
                }
            }
            .environmentObject(store)
            .preferredColorScheme(theme)
            .tint(Moni.accent)
            .environment(\.locale, Locale(identifier: "es_CR"))
            .onChange(of: phase) { _, new in store.phaseChanged(new) }
            .alert("MONI", isPresented: Binding(
                get: { store.message != nil },
                set: { if !$0 { store.message = nil } }
            )) {
                Button("Entendido", role: .cancel) { store.message = nil }
            } message: {
                Text(store.message ?? "")
            }
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject private var store: MoniStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionReduced: Bool { reduceMotion || store.profile.reduceMotion == true }

    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("Inicio", systemImage: "house") }
            NavigationStack { HistoryView() }
                .tabItem { Label("Movimientos", systemImage: "wallet.bifold") }
            NavigationStack { GoalsView() }
                .tabItem { Label("Metas", systemImage: "flag") }
            NavigationStack { DebtsView() }
                .tabItem { Label("Deudas", systemImage: "creditcard") }
            NavigationStack { ExploreView() }
                .tabItem { Label("Explorar", systemImage: "safari") }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let milestone = store.milestone {
                HStack {
                    StatusNote(title: milestone, icon: "checkmark.seal.fill")
                    Button { store.milestone = nil } label: { Label("Cerrar aviso", systemImage: "xmark").labelStyle(.iconOnly) }
                        .frame(minWidth: 44, minHeight: 44)
                }
                .padding(.horizontal, 16)
                .background(Moni.paper)
                .overlay { if !motionReduced { MilestoneConfetti().id(milestone) } }
                .transition(motionReduced ? .identity : .opacity)
            }
        }
        .animation(motionReduced ? nil : .easeInOut(duration: 0.22), value: store.milestone)
        .task(id: store.milestone) {
            guard store.milestone != nil else { return }
            do {
                try await Task.sleep(for: .seconds(7))
                store.milestone = nil
            } catch { }
        }
    }
}

struct RecoveryView: View {
    @EnvironmentObject private var store: MoniStore
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label("Tus datos están protegidos", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Volver a intentar") { store.reload() }
                .buttonStyle(.borderedProminent)
        }
    }
}
