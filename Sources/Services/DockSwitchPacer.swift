//
//  DockSwitchPacer.swift
//  Switchly
//
//  预览已显示时，决定指针换到另一个 Dock 图标后何时切换内容。
//

import Foundation

/// 每次切换都要查询窗口、重排面板并重启插件。指针快速扫过 Dock 时每秒会经过
/// 约二十个图标，逐个完整切换会持续占用 CPU，而这些内容用户根本来不及看。
///
/// 在图标间正常移动时立即切换；连续快速经过时等指针稳定，持续滑动则按上限跟随。
struct DockSwitchPacer {
    /// 上一个图标停留不足这个时间，视为只是路过。
    static let passingDwell: TimeInterval = 0.15
    /// 快速经过时，指针在同一图标上稳定这么久才切换。
    static let settleDelay: TimeInterval = 0.08
    /// 持续滑动时，内容最多落后这么久。
    static let maximumWait: TimeInterval = 0.25

    private var lastChange: Date?
    private var waitingSince: Date?

    /// 指针换到新图标时调用，返回切换前应等待的秒数，0 表示立即切换。
    mutating func delayForIconChange(at time: Date) -> TimeInterval {
        // 系统时间回拨时不能把旧时间当成刚刚发生。
        let dwell = lastChange.map { time.timeIntervalSince($0) } ?? .infinity
        lastChange = time
        guard waitingSince != nil || (dwell >= 0 && dwell < Self.passingDwell) else { return 0 }
        let start = waitingSince.flatMap { $0 <= time ? $0 : nil } ?? time
        waitingSince = start
        return min(Self.settleDelay, max(0, Self.maximumWait - time.timeIntervalSince(start)))
    }

    /// 内容已切换，结束本轮等待。
    mutating func didPresent() {
        waitingSince = nil
    }

    mutating func reset() {
        self = DockSwitchPacer()
    }
}
