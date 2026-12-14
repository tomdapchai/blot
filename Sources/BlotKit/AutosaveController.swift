import Foundation

public final class AutosaveController {
    private let debounce: TimeInterval
    private let save: () -> Void
    private var pending: DispatchWorkItem?
    private var timer: Timer?
    private var stopped = false

    public private(set) var isDirty = false

    public init(debounce: TimeInterval = 0.8, periodic: TimeInterval = 5, save: @escaping () -> Void) {
        self.debounce = debounce
        self.save = save
        timer = Timer.scheduledTimer(withTimeInterval: periodic, repeats: true) { [weak self] _ in
            guard let self, !self.stopped, self.isDirty else { return }
            self.writeNow()
        }
    }

    deinit {
        stop()
    }

    public func markDirty() {
        guard !stopped else { return }
        isDirty = true
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.stopped, self.isDirty else { return }
            self.writeNow()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    public func flush() {
        guard !stopped, isDirty else { return }
        pending?.cancel()
        writeNow()
    }

    public func stop() {
        stopped = true
        pending?.cancel()
        pending = nil
        timer?.invalidate()
        timer = nil
    }

    private func writeNow() {
        isDirty = false
        save()
    }
}
