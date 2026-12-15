import Foundation

/// Debounces note writes and flushes them on demand.
///
/// Main thread only: the timers are bound to the main run loop and every entry
/// point asserts it. Keeping all mutation on one thread is what makes the
/// guarantee real — `stop()` and a write in flight can never interleave, so a
/// stopped controller never writes.
public final class AutosaveController {
    private let debounce: TimeInterval
    /// Reports whether the note actually reached the disk. A closure returning
    /// false leaves the controller dirty, so the periodic timer retries it.
    private let save: () -> Bool
    private var pending: DispatchWorkItem?
    private var timer: Timer?
    private var stopped = false

    public private(set) var isDirty = false

    /// Called when `isDirty` flips, so tabs can show or clear their unsaved
    /// marker the moment a write succeeds or a new edit arrives.
    public var onDirtyChange: ((Bool) -> Void)?

    public init(debounce: TimeInterval = 0.8, periodic: TimeInterval = 5, save: @escaping () -> Bool) {
        self.debounce = debounce
        self.save = save
        assertMainThread()
        timer = Timer.scheduledTimer(withTimeInterval: periodic, repeats: true) { [weak self] _ in
            guard let self, !self.stopped, self.isDirty else { return }
            self.writeNow()
        }
    }

    deinit {
        stop()
    }

    public func markDirty() {
        assertMainThread()
        guard !stopped else { return }
        setDirty(true)
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.stopped, self.isDirty else { return }
            self.writeNow()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    @discardableResult
    public func flush() -> Bool {
        assertMainThread()
        guard !stopped else { return true }
        guard isDirty else { return true }
        pending?.cancel()
        writeNow()
        return !isDirty
    }

    public func stop() {
        assertMainThread()
        stopped = true
        pending?.cancel()
        pending = nil
        timer?.invalidate()
        timer = nil
    }

    private func writeNow() {
        guard !stopped else { return }
        // A failed write must not lose the fact that the note is unsaved: staying
        // dirty is what makes the periodic timer try again.
        let wrote = save()
        setDirty(!wrote)
    }

    private func setDirty(_ value: Bool) {
        guard isDirty != value else { return }
        isDirty = value
        onDirtyChange?(value)
    }

    private func assertMainThread(_ function: StaticString = #function) {
        precondition(
            Thread.isMainThread,
            "AutosaveController.\(function) must run on the main thread"
        )
    }
}
