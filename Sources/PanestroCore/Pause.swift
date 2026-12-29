/// Waits, and always throws when the task was cancelled. `Task.sleep` alone returns normally if the time was
/// already up when the cancel came.
nonisolated(nonsending) public func pause(_ seconds: Double) async throws {
    try await Task.sleep(for: .seconds(seconds))
    try Task.checkCancellation()
}
