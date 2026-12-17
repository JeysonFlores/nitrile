import Foundation
import Observation

enum BuildStatus {
    case ready, compiled, failed

    var title: String {
        switch self {
        case .ready: String(localized: "Ready")
        case .compiled: String(localized: "Compiled")
        case .failed: String(localized: "Build failed")
        }
    }
}

@MainActor
@Observable
final class BuildModel {
    private(set) var running = false
    private(set) var status = BuildStatus.ready
    private(set) var rendered: String?
    private(set) var log = Compiler.readyMessage
    private var generation = UUID()
    private(set) var buildIssues: [Problem] = []
    var liveIssues: [Problem] = []
    var issues: [Problem] { Problem.merge(build: buildIssues, live: liveIssues) }

    func clearIssues() {
        buildIssues = []
        liveIssues = []
    }

    func reset() {
        // Invalidate any result still in flight for the previous file.
        generation = UUID()
        running = false
        rendered = nil
        status = .ready
        log = Compiler.readyMessage
    }

    func compile(file url: URL?, source: @escaping () -> String,
                 display: @escaping (Data) -> Bool, onFailure: @escaping () -> Void) {
        guard !running else { return }
        running = true
        let request = generation
        let snapshot = source()
        Task { @MainActor [self] in
            defer { if request == generation { running = false } }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Compiler.render(snapshot, file: url)
                }.value
                guard request == generation else { return }
                log = result.log
                buildIssues = snapshot == source() ? result.problems : []
                if let data = result.pdf, display(data) {
                    rendered = snapshot
                    status = .compiled
                    return
                }
            } catch {
                guard request == generation else { return }
                log = error.localizedDescription
                buildIssues = []
            }
            if snapshot == source() && buildIssues.isEmpty {
                buildIssues = [Problem(file: url, message: String(log.suffix(300)))]
            }
            status = .failed
            onFailure()
        }
    }
}
