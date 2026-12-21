import Foundation
@preconcurrency import IOKit.hid

public protocol HIDTransport: Sendable {
    var isConnected: Bool { get async }
    var productID: UInt16? { get async }
    var isWired: Bool { get async }
    var disconnectEvents: AsyncStream<Void> { get }
    var attachmentEvents: AsyncStream<Void> { get }
    var statusChangeEvents: AsyncStream<DeviceStatusChangedEvent> { get }

    func startAttachmentMonitor() async
    func open() async throws
    func close() async
    func sendAndReceive(_ packet: [UInt8], matchingCommand: UInt8?, timeout: Duration) async throws -> [UInt8]
    func sendOutputReport(_ packet: [UInt8]) async throws
    func receiveInputReport(matchingCommand: UInt8?, timeout: Duration) async throws -> [UInt8]
}

public struct HIDEndpointCandidate: Sendable, Hashable {
    public let id: Int
    public let vendorID: UInt16
    public let productID: UInt16
    public let usagePage: UInt16
    public let usage: UInt16
    public let interfaceNumber: Int

    public init(id: Int, vendorID: UInt16, productID: UInt16, usagePage: UInt16, usage: UInt16, interfaceNumber: Int) {
        self.id = id
        self.vendorID = vendorID
        self.productID = productID
        self.usagePage = usagePage
        self.usage = usage
        self.interfaceNumber = interfaceNumber
    }
}

public func expandHIDDeviceCandidates(
    deviceIndex: Int,
    vendorID: UInt16,
    productID: UInt16,
    primaryUsagePage: UInt16,
    primaryUsage: UInt16,
    usagePairs: [(usagePage: UInt16, usage: UInt16)],
    interfaceNumber: Int
) -> [HIDEndpointCandidate] {
    let pairs = usagePairs.isEmpty ? [(primaryUsagePage, primaryUsage)] : usagePairs
    return pairs.map { pair in
        HIDEndpointCandidate(
            id: deviceIndex,
            vendorID: vendorID,
            productID: productID,
            usagePage: pair.0,
            usage: pair.1,
            interfaceNumber: interfaceNumber
        )
    }
}

public func selectBestVendorEndpoint(_ candidates: [HIDEndpointCandidate]) -> HIDEndpointCandidate? {
    var best: HIDEndpointCandidate?
    var bestScore = Int.min

    for candidate in candidates {
        guard candidate.vendorID == NoirProtocol.vid,
              candidate.productID == NoirProtocol.pidWired || candidate.productID == NoirProtocol.pidWireless
        else {
            continue
        }

        // CRITICAL FOR MACOS & INPUT INTEGRITY:
        // Never open or seize standard mouse pointer (0x01, 0x02), generic pointer (0x01, 0x01),
        // keyboard (0x01, 0x06), system control (0x01, 0x80), or consumer control (0x0C).
        if candidate.usagePage == 0x01 && [0x01, 0x02, 0x06, 0x80].contains(candidate.usage) {
            continue
        }
        if candidate.usagePage == 0x0C {
            continue
        }
        guard candidate.usagePage >= 0xFF00 else {
            continue
        }

        var score = 50
        if candidate.usagePage == 0xFF02 || candidate.usagePage == 0xFF04 {
            score += 30
        }
        if candidate.interfaceNumber == 1 {
            score += 20
        }

        if score > bestScore {
            bestScore = score
            best = candidate
        }
    }

    return best
}

public final class HIDReportBuffer: @unchecked Sendable {
    private struct Waiter {
        let id: UUID
        let matchingCommand: UInt8?
        let continuation: CheckedContinuation<[UInt8], Error>
        var timeoutTask: Task<Void, Never>?
    }

    private let lock = NSLock()
    private let capacity: Int
    private var ring: [[UInt8]] = []
    private var waiters: [Waiter] = []
    private let onStatusChanged: (@Sendable (DeviceStatusChangedEvent) -> Void)?

    public init(capacity: Int = 64, onStatusChanged: (@Sendable (DeviceStatusChangedEvent) -> Void)? = nil) {
        self.capacity = max(1, capacity)
        self.onStatusChanged = onStatusChanged
    }

    public func clearBufferedReports(matchingCommand: UInt8?) {
        lock.withLock {
            if let cmd = matchingCommand {
                ring.removeAll { $0.count >= 2 && $0[1] == cmd }
            } else {
                ring.removeAll()
            }
        }
    }

    public func enqueueInbound(reportID: UInt8, bytes: [UInt8]) {
        guard reportID == NoirProtocol.reportID, bytes.count >= NoirProtocol.packetLength else {
            return
        }
        let packet = bytes.count == NoirProtocol.packetLength
            ? bytes
            : Array(bytes.prefix(NoirProtocol.packetLength))

        let matchedWaiter: Waiter? = lock.withLock {
            if let waiterIdx = waiters.firstIndex(where: { $0.matchingCommand == nil || $0.matchingCommand == packet[1] }) {
                return waiters.remove(at: waiterIdx)
            }
            return nil
        }

        if let matchedWaiter {
            matchedWaiter.timeoutTask?.cancel()
            matchedWaiter.continuation.resume(returning: packet)
            return
        }

        if let statusEvent = DeviceStatusChangedEvent(packet: packet), statusEvent.hasAnyChange {
            onStatusChanged?(statusEvent)
            return
        }

        lock.withLock {
            if ring.count >= capacity {
                ring.removeFirst()
            }
            ring.append(packet)
        }
    }

    private func popMatchingReport(matchingCommand: UInt8?) -> [UInt8]? {
        lock.withLock {
            guard let ringIdx = ring.firstIndex(where: { matchingCommand == nil || ($0.count >= 2 && $0[1] == matchingCommand) }) else {
                return nil
            }
            return ring.remove(at: ringIdx)
        }
    }

    public func awaitReport(matchingCommand: UInt8?, timeout: Duration) async throws -> [UInt8] {
        let waiterID = UUID()

        if let fastPacket = popMatchingReport(matchingCommand: matchingCommand) {
            return fastPacket
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let buffered: [UInt8]? = lock.withLock {
                    if let ringIdx = ring.firstIndex(where: { matchingCommand == nil || ($0.count >= 2 && $0[1] == matchingCommand) }) {
                        return ring.remove(at: ringIdx)
                    }
                    let timeoutTask = Task.detached { [weak self] in
                        try? await Task.sleep(for: timeout)
                        guard !Task.isCancelled else { return }
                        self?.timeoutWaiter(id: waiterID, error: NoirError.timeout)
                    }
                    waiters.append(Waiter(
                        id: waiterID,
                        matchingCommand: matchingCommand,
                        continuation: continuation,
                        timeoutTask: timeoutTask
                    ))
                    return nil
                }
                if let buffered {
                    continuation.resume(returning: buffered)
                    return
                }
            }
        } onCancel: {
            self.timeoutWaiter(id: waiterID, error: CancellationError())
        }
    }

    private func timeoutWaiter(id: UUID, error: Error) {
        let waiter: Waiter? = lock.withLock {
            guard let idx = waiters.firstIndex(where: { $0.id == id }) else {
                return nil
            }
            return waiters.remove(at: idx)
        }
        waiter?.timeoutTask?.cancel()
        waiter?.continuation.resume(throwing: error)
    }

    public func failAllWaiters(with error: Error) {
        let pending: [Waiter] = lock.withLock {
            let copy = waiters
            waiters.removeAll()
            ring.removeAll()
            return copy
        }
        for waiter in pending {
            waiter.timeoutTask?.cancel()
            waiter.continuation.resume(throwing: error)
        }
    }
}

public final class IOKitHIDTransport: HIDTransport, @unchecked Sendable {
    private let stateLock = NSLock()
    private let reportBuffer: HIDReportBuffer
    private let disconnectContinuation: AsyncStream<Void>.Continuation
    public let disconnectEvents: AsyncStream<Void>
    private let attachmentContinuation: AsyncStream<Void>.Continuation
    public let attachmentEvents: AsyncStream<Void>
    private let statusChangeContinuation: AsyncStream<DeviceStatusChangedEvent>.Continuation
    public let statusChangeEvents: AsyncStream<DeviceStatusChangedEvent>

    private var activeDevice: IOHIDDevice?
    private var activeProductID: UInt16?
    private var runLoopThread: Thread?
    private var deviceRunLoop: CFRunLoop?
    private var keepAliveSource: CFRunLoopSource?
    private var inputBuffer = [UInt8](repeating: 0, count: 64)
    private var callbackContextPtr: UnsafeMutableRawPointer?
    private var monitorStarted = false
    private var monitorRunLoop: CFRunLoop?
    private var monitorSource: CFRunLoopSource?

    public init() {
        var cont: AsyncStream<Void>.Continuation!
        self.disconnectEvents = AsyncStream { continuation in
            cont = continuation
        }
        self.disconnectContinuation = cont

        var attachCont: AsyncStream<Void>.Continuation!
        self.attachmentEvents = AsyncStream { continuation in
            attachCont = continuation
        }
        self.attachmentContinuation = attachCont

        var statusCont: AsyncStream<DeviceStatusChangedEvent>.Continuation!
        self.statusChangeEvents = AsyncStream { continuation in
            statusCont = continuation
        }
        let resolvedStatusCont = statusCont!
        self.statusChangeContinuation = resolvedStatusCont

        self.reportBuffer = HIDReportBuffer(capacity: 64) { event in
            resolvedStatusCont.yield(event)
        }
    }

    deinit {
        stopAttachmentMonitor()
        disconnectContinuation.finish()
        attachmentContinuation.finish()
        statusChangeContinuation.finish()
    }

    public var isConnected: Bool {
        get async {
            stateLock.withLock { activeDevice != nil }
        }
    }

    public var productID: UInt16? {
        get async {
            stateLock.withLock { activeProductID }
        }
    }

    public var isWired: Bool {
        get async {
            await productID == NoirProtocol.pidWired
        }
    }

    public func startAttachmentMonitor() async {
        let alreadyStarted = stateLock.withLock { () -> Bool in
            if monitorStarted { return true }
            monitorStarted = true
            return false
        }
        guard !alreadyStarted else { return }

        let thread = Thread { [weak self] in
            guard let self else { return }
            guard let rl = CFRunLoopGetCurrent() else { return }

            var sourceCtx = CFRunLoopSourceContext(
                version: 0, info: nil, retain: nil, release: nil,
                copyDescription: nil, equal: nil, hash: nil, schedule: nil, cancel: nil, perform: nil
            )
            let source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &sourceCtx)
            CFRunLoopAddSource(rl, source, .defaultMode)

            let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            let matching: [String: Any] = [kIOHIDVendorIDKey as String: Int(NoirProtocol.vid)]
            IOHIDManagerSetDeviceMatching(mgr, matching as CFDictionary)

            let box = WeakAttachmentMonitorBox(transport: self)
            let boxPtr = Unmanaged.passRetained(box).toOpaque()

            IOHIDManagerRegisterDeviceMatchingCallback(mgr, { context, _, _, _ in
                guard let context else { return }
                let box = Unmanaged<WeakAttachmentMonitorBox>.fromOpaque(context).takeUnretainedValue()
                guard box.isPrimed else { return }
                box.transport?.attachmentContinuation.yield(())
            }, boxPtr)

            IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            _ = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))

            CFRunLoopPerformBlock(rl, CFRunLoopMode.defaultMode.rawValue) {
                box.isPrimed = true
            }

            self.stateLock.withLock {
                self.monitorRunLoop = rl
                self.monitorSource = source
            }

            CFRunLoopRun()

            IOHIDManagerRegisterDeviceMatchingCallback(mgr, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            if let source {
                CFRunLoopRemoveSource(rl, source, .defaultMode)
            }
            Unmanaged<WeakAttachmentMonitorBox>.fromOpaque(boxPtr).release()
        }
        thread.name = "com.noirgear.iokit-hotplug"
        thread.start()
    }

    private func stopAttachmentMonitor() {
        let (rl, source) = stateLock.withLock { () -> (CFRunLoop?, CFRunLoopSource?) in
            let r = monitorRunLoop
            let s = monitorSource
            monitorRunLoop = nil
            monitorSource = nil
            monitorStarted = false
            return (r, s)
        }
        if let rl {
            if let source {
                CFRunLoopRemoveSource(rl, source, .defaultMode)
            }
            CFRunLoopStop(rl)
        }
    }

    public func open() async throws {
        await close()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(IOHIDManagerOptions.independentDevices.rawValue))
        let matching: [String: Any] = [kIOHIDVendorIDKey as String: Int(NoirProtocol.vid)]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        guard let deviceSet = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !deviceSet.isEmpty else {
            throw NoirError.deviceNotFound
        }

        let devices = Array(deviceSet)
        let candidates: [HIDEndpointCandidate] = devices.enumerated().flatMap { idx, dev in
            expandHIDDeviceCandidates(
                deviceIndex: idx,
                vendorID: UInt16(Self.intProperty(dev, key: kIOHIDVendorIDKey) ?? 0),
                productID: UInt16(Self.intProperty(dev, key: kIOHIDProductIDKey) ?? 0),
                primaryUsagePage: UInt16(Self.intProperty(dev, key: kIOHIDPrimaryUsagePageKey) ?? 0),
                primaryUsage: UInt16(Self.intProperty(dev, key: kIOHIDPrimaryUsageKey) ?? 0),
                usagePairs: Self.usagePairsProperty(dev),
                interfaceNumber: Self.intProperty(dev, key: "bInterfaceNumber") ?? -1
            )
        }

        guard let selected = selectBestVendorEndpoint(candidates) else {
            throw NoirError.deviceNotFound
        }
        let targetDevice = devices[selected.id]

        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeUnknown {
            let granted = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    cont.resume(returning: IOHIDRequestAccess(kIOHIDRequestTypeListenEvent))
                }
            }
            if !granted {
                throw NoirError.permissionDenied
            }
        }

        let openResult = IOHIDDeviceOpen(targetDevice, IOOptionBits(kIOHIDOptionsTypeNone))
        if openResult == kIOReturnNotPermitted {
            throw NoirError.permissionDenied
        }
        guard openResult == kIOReturnSuccess else {
            throw NoirError.openFailed(openResult)
        }
        let deviceBox = SendableBox(value: targetDevice)

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let thread = Thread { [weak self] in
                guard let self else {
                    cont.resume(throwing: NoirError.disconnected)
                    return
                }
                let rl = CFRunLoopGetCurrent()!
                var sourceCtx = CFRunLoopSourceContext(
                    version: 0,
                    info: nil,
                    retain: nil,
                    release: nil,
                    copyDescription: nil,
                    equal: nil,
                    hash: nil,
                    schedule: nil,
                    cancel: nil,
                    perform: nil
                )
                let source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &sourceCtx)
                CFRunLoopAddSource(rl, source, .defaultMode)

                let dev = deviceBox.value
                let selfPtr = Unmanaged.passRetained(self).toOpaque()
                self.stateLock.withLock {
                    self.activeDevice = dev
                    self.activeProductID = selected.productID
                    self.deviceRunLoop = rl
                    self.keepAliveSource = source
                    self.callbackContextPtr = selfPtr
                }

                IOHIDDeviceScheduleWithRunLoop(dev, rl, CFRunLoopMode.defaultMode.rawValue)
                IOHIDDeviceRegisterRemovalCallback(dev, { context, _, _ in
                    guard let context else { return }
                    let transport = Unmanaged<IOKitHIDTransport>.fromOpaque(context).takeUnretainedValue()
                    transport.handleDeviceRemoved()
                }, selfPtr)

                self.inputBuffer.withUnsafeMutableBufferPointer { buf in
                    if let base = buf.baseAddress {
                        IOHIDDeviceRegisterInputReportCallback(
                            dev,
                            base,
                            buf.count,
                            { context, result, _, _, reportID, report, reportLength in
                                guard result == kIOReturnSuccess, let context, reportLength > 0 else { return }
                                let transport = Unmanaged<IOKitHIDTransport>.fromOpaque(context).takeUnretainedValue()
                                transport.handleInputReport(reportID: reportID, report: report, length: reportLength)
                            },
                            selfPtr
                        )
                    }
                }

                cont.resume(returning: ())
                CFRunLoopRun()
            }
            thread.name = "com.noirgear.iokit-hid"
            stateLock.lock()
            runLoopThread = thread
            stateLock.unlock()
            thread.start()
        }
    }

    public func close() async {
        teardown(notifyDisconnect: false)
    }

    public func sendAndReceive(_ packet: [UInt8], matchingCommand: UInt8?, timeout: Duration) async throws -> [UInt8] {
        reportBuffer.clearBufferedReports(matchingCommand: matchingCommand)
        try await sendOutputReport(packet)
        return try await reportBuffer.awaitReport(matchingCommand: matchingCommand, timeout: timeout)
    }

    public func sendOutputReport(_ packet: [UInt8]) async throws {
        guard packet.count == NoirProtocol.packetLength else {
            throw NoirError.invalidPayloadLength
        }
        guard let device = stateLock.withLock({ activeDevice }) else {
            throw NoirError.disconnected
        }

        let status = packet.withUnsafeBufferPointer { buf in
            IOHIDDeviceSetReport(
                device,
                kIOHIDReportTypeOutput,
                CFIndex(NoirProtocol.reportID),
                buf.baseAddress!,
                packet.count
            )
        }
        guard status == kIOReturnSuccess else {
            if status == kIOReturnNotAttached || status == kIOReturnOffline {
                teardown(notifyDisconnect: true)
                throw NoirError.disconnected
            }
            throw NoirError.writeFailed(status)
        }
    }

    public func receiveInputReport(matchingCommand: UInt8?, timeout: Duration) async throws -> [UInt8] {
        try await reportBuffer.awaitReport(matchingCommand: matchingCommand, timeout: timeout)
    }

    private func handleInputReport(reportID: UInt32, report: UnsafeMutablePointer<UInt8>, length: CFIndex) {
        guard reportID == UInt32(NoirProtocol.reportID) else { return }
        let count = Int(length)
        let buf = UnsafeBufferPointer(start: report, count: count)
        var normalized = [UInt8](repeating: 0, count: NoirProtocol.packetLength)
        if count >= NoirProtocol.packetLength && buf[0] == NoirProtocol.reportID {
            for i in 0..<NoirProtocol.packetLength {
                normalized[i] = buf[i]
            }
        } else if count >= NoirProtocol.packetLength - 1 {
            normalized[0] = NoirProtocol.reportID
            for i in 0..<(NoirProtocol.packetLength - 1) {
                normalized[i + 1] = buf[i]
            }
        } else {
            return
        }
        reportBuffer.enqueueInbound(reportID: NoirProtocol.reportID, bytes: normalized)
    }

    private func handleDeviceRemoved() {
        teardown(notifyDisconnect: true)
    }

    private func teardown(notifyDisconnect: Bool) {
        stateLock.lock()
        let device = activeDevice
        let rl = deviceRunLoop
        let source = keepAliveSource
        let ctxPtr = callbackContextPtr
        activeDevice = nil
        activeProductID = nil
        deviceRunLoop = nil
        keepAliveSource = nil
        runLoopThread = nil
        callbackContextPtr = nil
        stateLock.unlock()

        if let device {
            IOHIDDeviceRegisterInputReportCallback(device, &inputBuffer, 0, nil, nil)
            IOHIDDeviceRegisterRemovalCallback(device, nil, nil)
            if let rl {
                IOHIDDeviceUnscheduleFromRunLoop(device, rl, CFRunLoopMode.defaultMode.rawValue)
            }
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        if let rl, let source {
            CFRunLoopRemoveSource(rl, source, .defaultMode)
            CFRunLoopStop(rl)
        }
        if let ctxPtr {
            Unmanaged<IOKitHIDTransport>.fromOpaque(ctxPtr).release()
        }

        reportBuffer.failAllWaiters(with: NoirError.disconnected)
        if notifyDisconnect {
            disconnectContinuation.yield(())
        }
    }

    private static func intProperty(_ device: IOHIDDevice, key: String) -> Int? {
        guard let val = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return (val as? NSNumber)?.intValue
    }

    private static func usagePairsProperty(_ device: IOHIDDevice) -> [(usagePage: UInt16, usage: UInt16)] {
        guard let rawPairs = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]] else {
            return []
        }
        return rawPairs.compactMap { pair in
            guard let up = (pair[kIOHIDDeviceUsagePageKey] as? NSNumber)?.intValue,
                  let u = (pair[kIOHIDDeviceUsageKey] as? NSNumber)?.intValue
            else {
                return nil
            }
            return (UInt16(up), UInt16(u))
        }
    }
}

private struct SendableBox<T>: @unchecked Sendable {
    let value: T
}

private final class WeakAttachmentMonitorBox: @unchecked Sendable {
    weak var transport: IOKitHIDTransport?
    var isPrimed = false

    init(transport: IOKitHIDTransport) {
        self.transport = transport
    }
}
