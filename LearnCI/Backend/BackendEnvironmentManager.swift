#if DEBUG
import Foundation
import Observation

/// Holds this process's Backend environment and records the choice for the next launch.
@Observable
final class BackendEnvironmentManager {
    let launch: BackendLaunch
    /// The environment saved for the next launch. While set, the app is covered.
    private(set) var pending: AppConfig.Backend?
    /// True when a launch argument chose this process's environment.
    let isOverriddenByLaunchArgument: Bool

    @ObservationIgnored private let store: BackendSelectionStore
    @ObservationIgnored private var previousSavedID: String?
    @ObservationIgnored var stopAudio: () -> Void = {}

    init(launch: BackendLaunch, store: BackendSelectionStore = BackendSelectionStore(),
         arguments: [String] = ProcessInfo.processInfo.arguments) {
        self.launch = launch
        self.store = store
        isOverriddenByLaunchArgument = arguments.contains(BackendLaunch.argument)
    }

    var active: AppConfig.Backend? {
        if case .active(let backend, _) = launch { return backend }
        return nil
    }

    var environments: [BackendEnvironment] {
        switch launch {
        case .active(_, let catalog), .needsSelection(_, let catalog): catalog.environments
        case .invalidConfiguration: []
        }
    }

    var hasChoice: Bool { environments.count > 1 }

    func canSwitch(to environment: BackendEnvironment) -> Bool {
        environment.backend != nil && environment.id != active?.id
    }

    /// Saves `environment` for the next launch. This process keeps its own Backend.
    func confirmSwitch(to environment: BackendEnvironment) {
        guard pending == nil, canSwitch(to: environment), let backend = environment.backend else { return }
        previousSavedID = store.savedID
        store.savedID = backend.id
        stopAudio()
        pending = backend
    }

    /// Restores the choice that was saved before `confirmSwitch(to:)`.
    func cancelSwitch() {
        guard pending != nil else { return }
        store.savedID = previousSavedID
        previousSavedID = nil
        pending = nil
    }
}
#endif
