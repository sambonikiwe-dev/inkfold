import UIKit

/// How to ask iPadOS for time in the background, so tests can stand in for it.
struct BackgroundTasks {
    var begin: (_ name: String, _ expired: @escaping () -> Void) -> UIBackgroundTaskIdentifier
    var end: (UIBackgroundTaskIdentifier) -> Void

    static let app = BackgroundTasks(
        begin: { name, expired in UIApplication.shared.beginBackgroundTask(withName: name) { expired() } },
        end: { UIApplication.shared.endBackgroundTask($0) }
    )
}

/// Time for one job to finish after the app leaves the screen. It is given back
/// once, when the job ends or when iPadOS says the time is up.
final class BackgroundTime {
    private let tasks: BackgroundTasks
    private var task = UIBackgroundTaskIdentifier.invalid

    init(_ name: String, from tasks: BackgroundTasks) {
        self.tasks = tasks
        task = tasks.begin(name) { self.end() }
    }

    func end() {
        guard task != .invalid else { return }
        let ended = task
        task = .invalid
        tasks.end(ended)
    }
}
