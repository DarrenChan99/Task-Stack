/// One holder at a time, FIFO, with a priority lane (capture jumps ahead of background jobs).
public actor AsyncGate {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public func run<T: Sendable>(priority: Bool = false, _ body: @Sendable () async throws -> T) async rethrows -> T {
        if busy {
            await withCheckedContinuation { c in if priority { waiters.insert(c, at: 0) } else { waiters.append(c) } }
        } else {
            busy = true
        }
        defer { if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() } }
        return try await body()
    }
}
