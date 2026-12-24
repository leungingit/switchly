//
//  WindowListScan.swift
//  Switchly
//
//  系统窗口列表的低成本筛选。系统里可能有上万个离屏空窗口（例如系统进程残留），
//  因此按窗口执行的系统调用只能用在通过廉价条件的少数窗口上。
//

import CoreGraphics
import Foundation

enum WindowListScan {
    /// 从全量窗口列表里挑出普通应用的用户窗口，不判断桌面归属。
    ///
    /// 先比较列表自带的层级和尺寸，再查询所属应用，且每个进程只查一次。
    static func userWindows<App>(
        in entries: [[String: Any]],
        excluding seen: Set<CGWindowID>,
        ownPID: pid_t,
        isCancelled: () -> Bool = { false },
        regularApp: (pid_t) -> App?
    ) -> [(id: CGWindowID, pid: pid_t, app: App, bounds: CGRect, title: String)] {
        var seen = seen
        var apps: [pid_t: App?] = [:]
        var result: [(id: CGWindowID, pid: pid_t, app: App, bounds: CGRect, title: String)] = []
        for entry in entries {
            guard !isCancelled() else { return [] }
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 80, bounds.height >= 60,
                  let id = entry[kCGWindowNumber as String] as? CGWindowID, !seen.contains(id),
                  let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID else { continue }
            let app: App?
            if let known = apps[pid] {
                app = known
            } else {
                app = regularApp(pid)
                apps[pid] = .some(app)
            }
            guard let app else { continue }
            seen.insert(id)
            result.append((id, pid, app, bounds, entry[kCGWindowName as String] as? String ?? ""))
        }
        return result
    }

    /// 给定的窗口里哪些仍然存在（含离屏窗口）。只查询这些窗口，不枚举整个系统。
    static func existingWindowIDs(among ids: [CGWindowID]) -> Set<CGWindowID> {
        var values = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard !values.isEmpty,
              let array = CFArrayCreate(kCFAllocatorDefault, &values, values.count, nil),
              let entries = CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]] else { return [] }
        return Set(entries.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    }
}
