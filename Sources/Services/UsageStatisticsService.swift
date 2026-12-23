//
//  UsageStatisticsService.swift
//  Switchly
//
//  Local usage counters. See docs/plan/2026-09-29-statistics-panel.md (v3).
//
//  Two paths, deliberately disjoint:
//
//    record()  -- main thread, O(1), NO I/O. A dictionary increment plus a
//                 cached day key. Nothing here may touch the file system.
//    flush()   -- ioQueue (qos .utility), coalesced to at most one write in
//                 flight, always an atomic whole-file replace.
//
//  The split is the whole point: the shortcut callback that records a count
//  must never wait on a disk.
//

import Foundation

// MARK: - Persistence boundary

/// The file system, behind a protocol so tests can count writes (and so the
/// service itself never mentions `FileManager`).
protocol UsageStatisticsWriting: Sendable {
    /// Returns nil when no file exists yet.
    func load() throws -> UsageStatisticsFile?
    func write(_ file: UsageStatisticsFile) throws
}

final class UsageStatisticsAtomicWriter: UsageStatisticsWriting, @unchecked Sendable {
    static let directoryURL = storageDirectory(
        applicationSupport: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
        temporary: FileManager.default.temporaryDirectory
    )

    /// 与 AppDelegate 的单测宿主判断一致，防止遗漏注入的共享面板访问个人历史。
    static func storageDirectory(applicationSupport: URL, temporary: URL) -> URL {
        if NSClassFromString("XCTestCase") != nil {
            return temporary.appendingPathComponent("Switchly-usage-tests-\(UUID().uuidString)", isDirectory: true)
        }
        return applicationSupport.appendingPathComponent("Switchly", isDirectory: true)
    }

    static var defaultFileURL: URL {
        directoryURL.appendingPathComponent("usage-statistics.json")
    }

    let fileURL: URL

    private var temporaryURL: URL { fileURL.appendingPathExtension("tmp") }
    private var corruptURL: URL { fileURL.appendingPathExtension("corrupt") }

    init(fileURL: URL = UsageStatisticsAtomicWriter.defaultFileURL) {
        self.fileURL = fileURL
    }

    func load() throws -> UsageStatisticsFile? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        let file: UsageStatisticsFile
        do {
            file = try JSONDecoder().decode(UsageStatisticsFile.self, from: data)
        } catch {
            // Never silently delete user data: park it next to the live file.
            AppLogger.error("Usage statistics file is unreadable; backing it up. error=\(error)")
            try backUpCorruptFile()
            return nil
        }
        guard file.isReadable else {
            AppLogger.error("Usage statistics schemaVersion is newer than this build; backing it up")
            try backUpCorruptFile()
            return nil
        }
        return file
    }

    func write(_ file: UsageStatisticsFile) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(file)
        try data.write(to: temporaryURL, options: .atomic)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporaryURL)
        } else {
            try FileManager.default.moveItem(at: temporaryURL, to: fileURL)
        }
    }

    private func backUpCorruptFile() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        if FileManager.default.fileExists(atPath: corruptURL.path) {
            try FileManager.default.removeItem(at: corruptURL)
        }
        try FileManager.default.moveItem(at: fileURL, to: corruptURL)
    }
}

// MARK: - Service

/// 在提交快照的同步段内入队，保证清除不会被更早的快照覆盖。
/// result 只在 IO 队列写一次，读取均在 group 完成后。退出时不依赖主线程回调。
private final class StatisticsIO<Value: Sendable>: @unchecked Sendable {
    private let group = DispatchGroup()
    private var result: Result<Value, Error>!

    init(queue: DispatchQueue, operation: @escaping @Sendable () throws -> Value) {
        queue.async(group: group) {
            self.result = Result { try operation() }
        }
    }

    func value() async -> Result<Value, Error> {
        await withCheckedContinuation { continuation in
            group.notify(queue: .main) { continuation.resume(returning: self.result) }
        }
    }

    func wait(until deadline: DispatchTime) -> Result<Value, Error>? {
        guard group.wait(timeout: deadline) == .success else { return nil }
        return result
    }
}

@MainActor
protocol UsageStatisticsServiceProtocol: AnyObject {
    /// Main thread, O(1), no I/O.
    func record(_ kind: UsageEventKind, source: UsageEventSource, at date: Date)
    /// Value copy of the in-memory state.
    func snapshot() -> UsageStatisticsSnapshot
    func clear()
    /// Coalesced write on the io queue.
    func flush() async
    /// Termination only: waits at most `timeout`.
    func flushSync(timeout: TimeInterval)
}

@MainActor
final class UsageStatisticsService: UsageStatisticsServiceProtocol {
    static let shared = UsageStatisticsService()

    static let retentionDays = 400
    static let defaultFileURL = UsageStatisticsAtomicWriter.defaultFileURL

    /// The Preferences switch. Read on every record, so it is a plain flag
    /// rather than a settings load.
    var isEnabled = true

    /// Bumped on every mutation so the panel can tell when its cached
    /// aggregation is stale without diffing dictionaries.
    private(set) var revision = 0

    private let writer: UsageStatisticsWriting
    private let calendar: Calendar
    private let now: () -> Date
    private let ioQueue: DispatchQueue
    private let coalescingDelay: TimeInterval
    private let maxDelay: TimeInterval

    private var days: [String: [String: Int]] = [:]
    private var isDirty = false
    private var writeGeneration = 0
    private var firstDirtyAt: Date?
    private var pendingWrite: Task<Void, Never>?
    private typealias Write = (generation: Int, io: StatisticsIO<Void>)
    private var writing: Write?
    private var loading: StatisticsIO<UsageStatisticsFile?>?
    private var suddenTerminationDisabled = false
    private var didLoad = false

    private var cachedDayStart: Date?
    private var cachedDayKey: String?

    init(writer: UsageStatisticsWriting = UsageStatisticsAtomicWriter(),
         calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init,
         ioQueue: DispatchQueue = DispatchQueue(label: "com.switchly.usage-statistics.io", qos: .utility),
         coalescingDelay: TimeInterval = 2,
         maxDelay: TimeInterval = 5) {
        self.writer = writer
        self.calendar = calendar
        self.now = now
        self.ioQueue = ioQueue
        self.coalescingDelay = coalescingDelay
        self.maxDelay = maxDelay
    }

    // MARK: Loading

    /// 启动、统计面板和首次写入共享一次读取。等待期间仍可记数或清除。
    func awaitReady() async {
        guard !didLoad else { return }
        let load = initialLoad()
        finishLoad(load, result: await load.value())
    }

    private func initialLoad() -> StatisticsIO<UsageStatisticsFile?> {
        if let loading { return loading }
        let load = StatisticsIO(queue: ioQueue) { [writer] in try writer.load() }
        loading = load
        return load
    }

    private func finishLoad(_ load: StatisticsIO<UsageStatisticsFile?>,
                            result: Result<UsageStatisticsFile?, Error>) {
        guard loading === load else { return } // 已被其他等待者合并或被清除作废。
        loading = nil
        guard case let .success(loaded) = result else {
            AppLogger.error("Failed to load usage statistics; deferring writes to protect existing counts")
            return
        }
        didLoad = true
        // 首读失败时原定写入可能已被消耗。重新打开统计页后恢复合并写入。
        if isDirty { scheduleCoalescedWrite() }
        guard let loaded else { return }

        var merged = loaded.days
        for (key, counts) in days {
            merged[key, default: [:]].merge(counts) { $0 + $1 }
        }
        days = UsageStatisticsAggregator.prune(days: merged,
                                               keepingDays: Self.retentionDays,
                                               calendar: calendar,
                                               now: now())
        revision &+= 1
    }

    // MARK: Recording (main thread, zero I/O)

    func record(_ kind: UsageEventKind, source: UsageEventSource, at date: Date) {
        guard isEnabled else { return }
        let key = dayKey(for: date)
        days[key, default: [:]][UsageMetricKey.key(kind, source), default: 0] += 1
        revision &+= 1
        writeGeneration &+= 1
        markDirty()
    }

    /// Cached because the record path runs inside shortcut callbacks.
    private func dayKey(for date: Date) -> String {
        let dayStart = calendar.startOfDay(for: date)
        if let cachedDayStart, cachedDayStart == dayStart, let cachedDayKey {
            return cachedDayKey
        }
        let key = UsageDayKey.key(for: date, calendar: calendar)
        cachedDayStart = dayStart
        cachedDayKey = key
        return key
    }

    func snapshot() -> UsageStatisticsSnapshot {
        UsageStatisticsSnapshot(days: days)
    }

    func clear() {
        loading = nil
        didLoad = true
        days = [:]
        revision &+= 1
        writeGeneration &+= 1
        isDirty = true
        firstDirtyAt = now()
        disableSuddenTerminationIfNeeded()
        scheduleCoalescedWrite()
    }

    // MARK: Dirty tracking

    private func markDirty() {
        if !isDirty {
            isDirty = true
            firstDirtyAt = now()
            disableSuddenTerminationIfNeeded()
        }
        scheduleCoalescedWrite()
    }

    private func disableSuddenTerminationIfNeeded() {
        guard !suddenTerminationDisabled else { return }
        suddenTerminationDisabled = true
        ProcessInfo.processInfo.disableSuddenTermination()
    }

    private func enableSuddenTerminationIfNeeded() {
        guard suddenTerminationDisabled else { return }
        suddenTerminationDisabled = false
        ProcessInfo.processInfo.enableSuddenTermination()
    }

    /// Coalescing window: 2 s after the first dirty record, and never later
    /// than `maxDelay` -- a burst of shortcut presses cannot postpone
    /// the write forever.
    private func scheduleCoalescedWrite() {
        guard pendingWrite == nil, writing == nil else { return }
        let elapsed = firstDirtyAt.map { now().timeIntervalSince($0) } ?? 0
        let remaining = max(0, maxDelay - elapsed)
        let delay = max(0, min(coalescingDelay, remaining))
        pendingWrite = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.pendingWrite = nil
            await self?.writeNow()
        }
    }

    private func cancelPendingWrite() {
        pendingWrite?.cancel()
        pendingWrite = nil
    }

    // MARK: Writing (io queue)

    private func beginWrite() -> Write {
        cancelPendingWrite()
        let file = UsageStatisticsFile(days: days)
        let io = StatisticsIO(queue: ioQueue) { [writer] in
            do {
                try writer.write(file)
            } catch {
                // 一次重试。仍失败时保留脏数据，等下次记数或显式刷新再尝试。
                try writer.write(file)
            }
        }
        let write = (generation: writeGeneration, io: io)
        writing = write
        return write
    }

    private func finishWrite(_ write: Write, result: Result<Void, Error>) {
        guard writing?.io === write.io else { return }
        writing = nil
        if case let .failure(error) = result {
            AppLogger.error("Failed to write usage statistics after retry. error=\(error)")
        }
        guard write.generation == writeGeneration else {
            scheduleCoalescedWrite()
            return
        }
        guard case .success = result else { return }
        isDirty = false
        firstDirtyAt = nil
        enableSuddenTerminationIfNeeded()
    }

    private func writeNow() async {
        guard isDirty else { return }
        if !didLoad { await awaitReady() }
        guard didLoad, isDirty else { return }

        // 清除后请求的 flush 必须等旧写入结束，并完成包含本次变更的写入。
        if let previous = writing {
            finishWrite(previous, result: await previous.io.value())
        }
        guard isDirty else { return }
        let current = writing ?? beginWrite()
        finishWrite(current, result: await current.io.value())
    }

    func flush() async {
        guard isDirty else { return }
        cancelPendingWrite()
        await writeNow()
    }

    func flushSync(timeout: TimeInterval) {
        cancelPendingWrite()
        guard isDirty else { return }

        // 退出只有一个总时限。首读未完成时不能用本次运行的增量覆盖历史。
        let deadline = DispatchTime.now() + timeout
        if !didLoad {
            let load = initialLoad()
            guard let result = load.wait(until: deadline) else {
                // 退出若被推迟，首读完成后仍能恢复保存。
                Task { [weak self] in
                    let result = await load.value()
                    self?.finishLoad(load, result: result)
                }
                return
            }
            finishLoad(load, result: result)
            guard didLoad else { return }
        }
        if let previous = writing {
            guard let result = previous.io.wait(until: deadline) else { return }
            finishWrite(previous, result: result)
            guard isDirty else { return }
        }
        guard DispatchTime.now() < deadline else { return }
        let write = beginWrite()
        if let result = write.io.wait(until: deadline) {
            finishWrite(write, result: result)
        } else {
            Task { [weak self] in
                let result = await write.io.value()
                self?.finishWrite(write, result: result)
            }
        }
    }
}
