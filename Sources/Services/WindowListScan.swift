//
//  WindowListScan.swift
//  Switchly
//
//  系统窗口列表的低成本筛选。系统里可能有上万个离屏空窗口（例如系统进程残留），
//  因此按窗口执行的系统调用只能用在通过廉价条件的少数窗口上。
//

import ApplicationServices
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

    /// AX 窗口是否为用户窗口。
    ///
    /// 原生 AppKit 窗口最小化后，系统把它的子角色从标准窗口改报为对话框，恢复后又变回来。
    static func isUserWindow(subrole: String?, isMinimized: Bool) -> Bool {
        subrole == kAXStandardWindowSubrole as String
            || (isMinimized && subrole == kAXDialogSubrole as String)
    }

    /// 拥有普通层级、尺寸足够的窗口的进程，含离屏和最小化窗口。
    static func windowOwners(in entries: [[String: Any]]) -> Set<pid_t> {
        Set(entries.compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let boundsDict = entry[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 80, bounds.height >= 60 else { return nil }
            return entry[kCGWindowOwnerPID as String] as? pid_t
        })
    }

    /// 程序位于某个常规应用包内的辅助进程。
    static func helpers<App>(among candidates: [App], of regularApps: [App], path: (App) -> String?) -> [App] {
        guard !candidates.isEmpty else { return [] }
        let roots = regularApps.compactMap(path).filter { $0.hasSuffix(".app") }
        return candidates.filter { candidate in
            guard let candidatePath = path(candidate) else { return false }
            return roots.contains { WindowAttribution.path(candidatePath, isInside: $0) }
        }
    }

    /// 盖在窗口内容区上的同进程无标题图层。`entries` 须为屏上窗口，由前到后排列。
    static func contentLayerIDs(of windowID: CGWindowID, in entries: [[String: Any]]) -> [CGWindowID] {
        func bounds(_ entry: [String: Any]) -> CGRect? {
            (entry[kCGWindowBounds as String] as? [String: Any]).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
        }
        guard let index = entries.firstIndex(where: { $0[kCGWindowNumber as String] as? CGWindowID == windowID }),
              let pid = entries[index][kCGWindowOwnerPID as String] as? pid_t,
              let window = bounds(entries[index]) else { return [] }
        return entries[..<index].compactMap { entry in
            guard entry[kCGWindowOwnerPID as String] as? pid_t == pid,
                  (entry[kCGWindowLayer as String] as? Int) == 0,
                  (entry[kCGWindowName as String] as? String ?? "").isEmpty,
                  let layer = bounds(entry), WindowGeometryRules.isContentLayer(layer, of: window) else { return nil }
            return entry[kCGWindowNumber as String] as? CGWindowID
        }
    }

    /// 供 CoreGraphics 窗口接口使用的编号数组；元素是编号本身，不是对象。
    static func windowArray(_ ids: [CGWindowID]) -> CFArray? {
        var values = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard !values.isEmpty else { return nil }
        return CFArrayCreate(kCFAllocatorDefault, &values, values.count, nil)
    }

    /// 给定的窗口里哪些仍然存在（含离屏窗口）。只查询这些窗口，不枚举整个系统。
    static func existingWindowIDs(among ids: [CGWindowID]) -> Set<CGWindowID> {
        guard let array = windowArray(ids),
              let entries = CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]] else { return [] }
        return Set(entries.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    }
}
