//
//  RunningAppIndex.swift
//  Switchly
//
//  按程序路径查找运行中的应用。
//
//  `NSWorkspace.runningApplications` 每次返回全新的对象，它们的路径等属性要重新向
//  系统查询：两百多个进程一次约 10–20 ms，而切换一次 Dock 预览要查找两三遍。
//  进程的程序路径在运行期间不变，所以这里持有列表，只在进程启动或退出时重建。
//

import AppKit

final class RunningAppIndex {
    static let shared = RunningAppIndex()

    /// 查不到目标时，列表超过这个时间就重建一次，兜底可能漏掉的启动通知。
    static let missRebuildInterval: TimeInterval = 1

    private struct Entry {
        let app: NSRunningApplication
        let pid: pid_t
        /// 启动初期系统可能还没给出程序包路径；为空时每次现查，不缓存。
        let path: String?

        init(_ app: NSRunningApplication) {
            self.app = app
            pid = app.processIdentifier
            let known = WindowAttribution.path(of: app)
            // 没有程序包的普通可执行文件不会再变；位于 .app 内的可能只是还没启动完。
            let mayStillBeLaunching = app.bundleURL == nil && known?.contains(".app/") != false
            path = mayStillBeLaunching ? nil : known
        }

        var currentPath: String? { path ?? WindowAttribution.path(of: app) }
    }

    private let runningApps: () -> [NSRunningApplication]
    private let now: () -> Date
    private let lock = NSLock()
    private var entries: [Entry]?
    private var builtAt = Date.distantPast
    /// 重建期间列表又变化时，丢弃这次重建的结果。
    private var revision = 0
    private var observation: NSKeyValueObservation?

    init(runningApps: @escaping () -> [NSRunningApplication] = { NSWorkspace.shared.runningApplications },
         observesWorkspace: Bool = true,
         now: @escaping () -> Date = Date.init) {
        self.runningApps = runningApps
        self.now = now
        if observesWorkspace {
            observation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
                self?.invalidate()
            }
        }
    }

    func invalidate() {
        lock.lock()
        entries = nil
        revision += 1
        lock.unlock()
    }

    /// 属于某个产品（含其内嵌程序包）的进程，顺序与系统列表一致。
    func apps(inProduct productRoot: URL) -> [NSRunningApplication] {
        let rootPath = productRoot.standardizedFileURL.path
        return apps { WindowAttribution.path($0, isInside: rootPath) }
    }

    /// 程序包路径完全相同的进程，即同一应用的各个实例。
    func apps(bundlePath: String) -> [NSRunningApplication] {
        apps { $0 == bundlePath }
    }

    /// 从给定进程里挑出属于某个产品的。不在系统应用列表里的辅助进程逐个查询。
    func pids(_ candidates: Set<pid_t>, inProduct productRoot: URL) -> Set<pid_t> {
        let rootPath = productRoot.standardizedFileURL.path
        var unknown = candidates
        var result: Set<pid_t> = []
        for entry in currentEntries() where unknown.remove(entry.pid) != nil {
            if let path = entry.currentPath, WindowAttribution.path(path, isInside: rootPath) {
                result.insert(entry.pid)
            }
        }
        for pid in unknown {
            if let app = NSRunningApplication(processIdentifier: pid),
               WindowAttribution.process(app, belongsTo: productRoot) {
                result.insert(pid)
            }
        }
        return result
    }

    private func apps(matching matches: (String) -> Bool) -> [NSRunningApplication] {
        let found = Self.filter(currentEntries(), matches)
        guard found.isEmpty, rebuildAfterMiss() else { return found }
        return Self.filter(currentEntries(), matches)
    }

    private static func filter(_ entries: [Entry], _ matches: (String) -> Bool) -> [NSRunningApplication] {
        entries.compactMap { entry in
            guard let path = entry.currentPath, matches(path),
                  !entry.app.isTerminated else { return nil }
            return entry.app
        }
    }

    private func currentEntries() -> [Entry] {
        lock.lock()
        if let entries {
            lock.unlock()
            return entries
        }
        let expected = revision
        lock.unlock()

        // 查询系统时不持锁。
        let startedAt = now()
        let built = runningApps().map(Entry.init)
        lock.lock()
        if revision == expected {
            entries = built
            builtAt = startedAt
        }
        lock.unlock()
        return built
    }

    private func rebuildAfterMiss() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let age = now().timeIntervalSince(builtAt)
        guard entries == nil || age < 0 || age >= Self.missRebuildInterval else { return false }
        entries = nil
        return true
    }
}
