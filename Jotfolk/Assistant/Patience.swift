import Foundation

/// Waits for something that may never answer: at most so long, and not a moment more once the work
/// is stopped. A web page put to sleep with the app, for one, neither answers nor hears that it's
/// been stopped, and whoever waited for it stayed there for good.
@MainActor
enum Patience {
    struct RanOut: Error {}

    static func wait<Value>(_ seconds: Double, for work: @escaping @MainActor () async throws -> Value) async throws -> Value {
        let wait = Wait<Value>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                wait.continuation = continuation
                guard !Task.isCancelled else { return wait.end(.failure(CancellationError())) }
                wait.work = Task {
                    do { wait.end(.success(try await work())) } catch { wait.end(.failure(error)) }
                }
                wait.clock = Task {
                    guard (try? await Task.sleep(for: .seconds(seconds))) != nil else { return }
                    wait.end(.failure(RanOut()))
                }
            }
        } onCancel: {
            Task { @MainActor in wait.end(.failure(CancellationError())) }
        }
    }

    /// Whatever comes first ends it; what comes later is nobody's.
    private final class Wait<Value> {
        var continuation: CheckedContinuation<Value, any Error>?
        var work: Task<Void, Never>?
        var clock: Task<Void, Never>?

        func end(_ result: Result<Value, any Error>) {
            guard let continuation else { return }
            self.continuation = nil
            work?.cancel()
            clock?.cancel()
            continuation.resume(with: result)
        }
    }
}
