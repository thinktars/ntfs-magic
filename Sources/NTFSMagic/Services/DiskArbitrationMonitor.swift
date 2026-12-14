import DiskArbitration
import Foundation
import os

final class DiskArbitrationMonitor: @unchecked Sendable {
    private final class CallbackContext: @unchecked Sendable {
        private let queue: DispatchQueue
        private let debounceMilliseconds: Int
        private let onChange: @Sendable () -> Void
        private let protectedBSDNames = OSAllocatedUnfairLock(initialState: Set<String>())
        private var isActive = true
        private var pendingWorkItem: DispatchWorkItem?

        init(
            queue: DispatchQueue,
            debounceMilliseconds: Int,
            initialProtectedBSDNames: Set<String>,
            onChange: @escaping @Sendable () -> Void
        ) {
            self.queue = queue
            self.debounceMilliseconds = debounceMilliseconds
            self.onChange = onChange
            self.protectedBSDNames.withLock { $0 = initialProtectedBSDNames }
        }

        func setProtectedBSDNames(_ names: Set<String>) {
            protectedBSDNames.withLock { $0 = names }
        }

        func shouldBlockAutoMount(bsdName: String) -> Bool {
            protectedBSDNames.withLock { $0.contains(bsdName) }
        }

        func handleDiskEvent() {
            guard isActive else { return }

            pendingWorkItem?.cancel()

            let workItem = DispatchWorkItem { [weak self] in
                guard let self, self.isActive else { return }
                self.pendingWorkItem = nil
                let callback = self.onChange
                DispatchQueue.global(qos: .userInitiated).async {
                    callback()
                }
            }

            pendingWorkItem = workItem
            queue.asyncAfter(
                deadline: .now() + .milliseconds(debounceMilliseconds),
                execute: workItem
            )
        }

        func invalidate() {
            isActive = false
            pendingWorkItem?.cancel()
            pendingWorkItem = nil
        }
    }

    private let queue = DispatchQueue(label: "com.ntfsmagic.diskarbitration", qos: .utility)
    private let debounceMilliseconds: Int
    private let onChange: @Sendable () -> Void

    // All mutable session state is strictly accessed on `queue`.
    private var session: DASession?
    private var callbackContext: CallbackContext?
    private var contextPointer: UnsafeMutableRawPointer?
    private var latestProtectedBSDNames: Set<String> = []

    init(
        debounceMilliseconds: Int = 250,
        onChange: @escaping @Sendable () -> Void
    ) {
        self.debounceMilliseconds = debounceMilliseconds
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    func setProtectedReadWriteBSDNames(_ bsdNames: Set<String>) {
        queue.async { [self] in
            latestProtectedBSDNames = bsdNames
            callbackContext?.setProtectedBSDNames(bsdNames)
        }
    }

    func start() {
        queue.sync {
            guard session == nil else { return }
            guard let newSession = DASessionCreate(kCFAllocatorDefault) else { return }

            let context = CallbackContext(
                queue: queue,
                debounceMilliseconds: debounceMilliseconds,
                initialProtectedBSDNames: latestProtectedBSDNames,
                onChange: onChange
            )
            let pointer = Unmanaged.passRetained(context).toOpaque()

            DARegisterDiskAppearedCallback(
                newSession,
                nil,
                Self.diskAppearedCallback,
                pointer
            )
            DARegisterDiskDisappearedCallback(
                newSession,
                nil,
                Self.diskDisappearedCallback,
                pointer
            )
            DARegisterDiskDescriptionChangedCallback(
                newSession,
                nil,
                nil,
                Self.diskDescriptionChangedCallback,
                pointer
            )
            DARegisterDiskMountApprovalCallback(
                newSession,
                nil,
                Self.diskMountApprovalCallback,
                pointer
            )

            DASessionSetDispatchQueue(newSession, queue)

            session = newSession
            callbackContext = context
            contextPointer = pointer
        }
    }

    func stop() {
        queue.sync {
            guard let activeSession = session,
                  let pointer = contextPointer,
                  let context = callbackContext else {
                return
            }

            context.invalidate()

            DAUnregisterCallback(
                activeSession,
                unsafeBitCast(Self.diskAppearedCallback, to: UnsafeMutableRawPointer.self),
                pointer
            )
            DAUnregisterCallback(
                activeSession,
                unsafeBitCast(Self.diskDisappearedCallback, to: UnsafeMutableRawPointer.self),
                pointer
            )
            DAUnregisterCallback(
                activeSession,
                unsafeBitCast(Self.diskDescriptionChangedCallback, to: UnsafeMutableRawPointer.self),
                pointer
            )
            DAUnregisterCallback(
                activeSession,
                unsafeBitCast(Self.diskMountApprovalCallback, to: UnsafeMutableRawPointer.self),
                pointer
            )
            DASessionSetDispatchQueue(activeSession, nil)

            session = nil
            callbackContext = nil
            contextPointer = nil

            let retainedContext = Unmanaged<CallbackContext>.fromOpaque(pointer).takeRetainedValue()
            queue.async {
                _ = retainedContext
            }
        }
    }

    private static let diskAppearedCallback: DADiskAppearedCallback = { _, context in
        guard let context else { return }
        Unmanaged<CallbackContext>.fromOpaque(context).takeUnretainedValue().handleDiskEvent()
    }

    private static let diskDisappearedCallback: DADiskDisappearedCallback = { _, context in
        guard let context else { return }
        Unmanaged<CallbackContext>.fromOpaque(context).takeUnretainedValue().handleDiskEvent()
    }

    private static let diskDescriptionChangedCallback: DADiskDescriptionChangedCallback = { _, _, context in
        guard let context else { return }
        Unmanaged<CallbackContext>.fromOpaque(context).takeUnretainedValue().handleDiskEvent()
    }

    private static let diskMountApprovalCallback: DADiskMountApprovalCallback = { disk, context in
        guard let context,
              let rawName = DADiskGetBSDName(disk) else {
            return nil
        }
        let bsdName = String(cString: rawName)
        let ctx = Unmanaged<CallbackContext>.fromOpaque(context).takeUnretainedValue()
        guard ctx.shouldBlockAutoMount(bsdName: bsdName) else {
            return nil
        }
        let dissenter = DADissenterCreate(
            kCFAllocatorDefault,
            DAReturn(kDAReturnBusy),
            "Mounted read-write by NTFS Magic" as CFString
        )
        return Unmanaged.passRetained(dissenter)
    }
}
