#if DEBUG
import SwiftUI
import UIKit

// MARK: Badge

/// Compact label naming the active environment when more than one is configured.
struct BackendEnvironmentBadge: View {
    @Environment(BackendEnvironmentManager.self) private var manager: BackendEnvironmentManager?

    var body: some View {
        if let manager, manager.hasChoice, let active = manager.active {
            Text(active.name)
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color.primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary, lineWidth: 1.5))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Backend environment: \(active.name)")
                .accessibilityIdentifier("backend.badge")
        }
    }
}

/// Puts the badge on its own row when the header is too narrow for it.
struct BackendHeaderBadgeRow: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        VStack(spacing: 8) {
            content
            if isShown { BackendEnvironmentBadge() }
        }
    }
}

// MARK: Picker

/// Menu of configured environments. Choosing one asks for confirmation.
struct BackendEnvironmentPicker: View {
    enum Style { case signIn, profile, recovery }

    @Environment(BackendEnvironmentManager.self) private var manager: BackendEnvironmentManager?
    let style: Style
    @State private var candidate: BackendEnvironment?

    var body: some View {
        if let manager {
            switch style {
            case .signIn:
                if manager.hasChoice {
                    menu(manager) {
                        HStack(spacing: 8) {
                            Image(systemName: "server.rack")
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Environment").font(.subheadline.weight(.semibold))
                                if let active = manager.active {
                                    Text("\(active.name) · \(active.host)").font(.caption)
                                }
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            case .profile:
                if manager.hasChoice {
                    menu(manager) {
                        LabeledContent {
                            HStack(spacing: 6) {
                                Text(manager.active?.name ?? "")
                                Image(systemName: "chevron.up.chevron.down").font(.caption)
                            }
                            .foregroundStyle(Color.accentColor)
                        } label: {
                            Text("Environment").foregroundStyle(Color.primary)
                        }
                        .contentShape(Rectangle())
                    }
                } else {
                    LabeledContent("Environment", value: manager.active?.name ?? "")
                }
                if let active = manager.active {
                    LabeledContent("Host") {
                        Text(active.host)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
            case .recovery:
                menu(manager) {
                    Label("Environment", systemImage: "server.rack")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func menu<Content: View>(_ manager: BackendEnvironmentManager, @ViewBuilder label: () -> Content) -> some View {
        Menu {
            ForEach(manager.environments) { environment in
                Button {
                    if manager.canSwitch(to: environment) { candidate = environment }
                } label: {
                    if environment.id == manager.active?.id {
                        Label(environment.name, systemImage: "checkmark")
                    } else if environment.backend == nil {
                        Label("\(environment.name) (Unavailable)", systemImage: "exclamationmark.triangle")
                    } else {
                        Text(environment.name)
                    }
                    Text(detail(environment))
                }
                .disabled(environment.backend == nil)
                .accessibilityLabel(accessibilityLabel(environment, isActive: environment.id == manager.active?.id))
            }
        } label: {
            label()
        }
        .accessibilityLabel("Environment")
        .accessibilityValue(manager.active.map { "\($0.name), \($0.host)" } ?? "None selected")
        .accessibilityHint("Choose the Backend LearnCI uses after it reopens.")
        .accessibilityIdentifier("backend.picker")
        .confirmationDialog(
            "Switch to \(candidate?.name ?? "")?",
            isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
            titleVisibility: .visible,
            presenting: candidate
        ) { environment in
            Button("Switch to \(environment.name)") { manager.confirmSwitch(to: environment) }
            Button("Cancel", role: .cancel) {}
        } message: { environment in
            Text("LearnCI will use \(environment.name) (\(environment.host ?? "")) the next time it opens. Each environment keeps its own account and data.")
        }
    }

    private func detail(_ environment: BackendEnvironment) -> String {
        [environment.host, environment.unavailableReason].compactMap { $0 }.joined(separator: " · ")
    }

    private func accessibilityLabel(_ environment: BackendEnvironment, isActive: Bool) -> String {
        var parts = [environment.name]
        if isActive { parts.append("current") }
        if let host = environment.host { parts.append(host) }
        if let reason = environment.unavailableReason { parts.append("unavailable. \(reason)") }
        return parts.joined(separator: ", ")
    }
}

// MARK: Full screens

private struct BackendStatusScreen<Actions: View>: View {
    let icon: String
    let title: String
    let message: String
    var footnote: String? = nil
    @ViewBuilder var actions: Actions

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: icon)
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                    if let footnote {
                        Text(footnote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    actions
                        .padding(.top, 8)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
        }
        .background(Color(.systemBackground))
    }
}

struct BackendReopenView: View {
    @Environment(BackendEnvironmentManager.self) private var manager

    var body: some View {
        if let pending = manager.pending {
            BackendStatusScreen(
                icon: "arrow.triangle.2.circlepath",
                title: "Reopen LearnCI",
                message: "LearnCI will use \(pending.name) (\(pending.host)) the next time it opens. Close the app from the app switcher, then open it again.",
                footnote: manager.isOverriddenByLaunchArgument
                    ? "This launch used \(BackendLaunch.argument). Remove that argument before reopening, or it will take priority."
                    : nil
            ) {
                Button("Cancel") { manager.cancelSwitch() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityHint(manager.active.map { "Stay on \($0.name)." } ?? "Return to the environment list.")
                    .accessibilityIdentifier("backend.cancelSwitch")
            }
        }
    }
}

/// Shown instead of the app when no environment could be activated.
struct BackendLaunchProblemView: View {
    @Environment(BackendEnvironmentManager.self) private var manager

    var body: some View {
        switch manager.launch {
        case .active:
            EmptyView()
        case .invalidConfiguration(let message):
            BackendStatusScreen(
                icon: "exclamationmark.octagon",
                title: "Environment Configuration Error",
                message: message,
                footnote: "Fix Config/BackendEnvironments.json and rebuild LearnCI. The app has not connected to any Backend."
            ) { EmptyView() }
        case .needsSelection(let reason, let catalog):
            if manager.pending != nil {
                BackendReopenView()
            } else {
                BackendStatusScreen(
                    icon: "server.rack",
                    title: "Choose an Environment",
                    message: reason,
                    footnote: "LearnCI has not connected to any Backend."
                ) {
                    VStack(spacing: 16) {
                        BackendEnvironmentPicker(style: .recovery)
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(catalog.environments) { environment in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(environment.name).font(.headline)
                                    if let host = environment.host {
                                        Text(host).font(.footnote.monospaced()).foregroundStyle(.secondary)
                                    }
                                    if let problem = environment.unavailableReason {
                                        Label("Unavailable: \(problem)", systemImage: "exclamationmark.triangle")
                                            .font(.footnote)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .multilineTextAlignment(.leading)
                    }
                }
            }
        }
    }
}

// MARK: Cover

/// Covers the whole window, including presented sheets, while a switch is pending.
private struct BackendReopenCover: ViewModifier {
    let manager: BackendEnvironmentManager
    @State private var cover = CoverWindow()

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(manager.pending != nil)
            .onChange(of: manager.pending != nil) { _, isPending in
                if isPending {
                    cover.show(BackendReopenView().environment(manager))
                } else {
                    cover.hide()
                }
            }
    }

    private final class CoverWindow {
        private var window: UIWindow?
        private weak var previous: UIWindow?

        func show(_ view: some View) {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard window == nil, let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
            previous = scene.keyWindow
            previous?.endEditing(true)
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 1
            let controller = UIHostingController(rootView: view)
            controller.view.accessibilityViewIsModal = true
            window.rootViewController = controller
            window.makeKeyAndVisible()
            self.window = window
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }

        func hide() {
            window?.isHidden = true
            window = nil
            previous?.makeKey()
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
    }
}

extension View {
    func backendReopenCover(_ manager: BackendEnvironmentManager) -> some View {
        modifier(BackendReopenCover(manager: manager))
    }
}
#endif
