//
//  DockSweepDetector.swift
//  Switchly
//
//  预览已显示时，区分指针是在 Dock 上快速滑过，还是正常换到下一个图标。
//

import Foundation

/// 滑过时每个图标都要立刻有预览，但只有停留下来的才值得加载插件、扫描窗口和
/// 重新截图，因此滑过时先给速览，稳定后再补全。
struct DockSweepDetector {
    /// 上一个图标停留不足这个时间，视为正在滑过。
    ///
    /// 日常来回滑动约每秒经过四个图标，这个速度下逐个加载完整内容已占用约 40% CPU。
    static let passingDwell: TimeInterval = 0.5
    /// 速览后在同一图标上停留这么久，开始补全。
    static let settleDelay: TimeInterval = 0.25

    private var lastChange: Date?

    /// 指针换到新图标时调用，返回是否正在快速滑过。
    mutating func isPassing(at time: Date) -> Bool {
        let dwell = lastChange.map { time.timeIntervalSince($0) }
        lastChange = time
        // 系统时间回拨时不能把旧时间当成刚刚发生。
        guard let dwell, dwell >= 0 else { return false }
        return dwell < Self.passingDwell
    }

    mutating func reset() {
        lastChange = nil
    }
}
