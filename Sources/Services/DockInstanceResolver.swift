import AppKit
import ApplicationServices

struct DockIconIdentity: Equatable {
    let dockPID: pid_t
    let element: AXUIElement

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.dockPID == rhs.dockPID && CFEqual(lhs.element, rhs.element)
    }
}

struct DockProcessIdentity: Hashable {
    let pid: pid_t
    let startedAt: Date

    init?(pid: pid_t) {
        guard let startedAt = WindowCaptureProcessIdentity.startedAt(pid: pid) else { return nil }
        self.init(pid: pid, startedAt: startedAt)
    }

    init(pid: pid_t, startedAt: Date) {
        self.pid = pid
        self.startedAt = startedAt
    }

    var isCurrent: Bool { WindowCaptureProcessIdentity.startedAt(pid: pid) == startedAt }
}

enum DockWindowTarget: Equatable {
    case product
    case instance(DockProcessIdentity)
    case unresolved
}

/// 一个 Dock 会话中的映射。元素只在所属 Dock 进程仍存活时可用于匹配。
struct DockInstanceResolver {
    struct Group: Equatable {
        var icons: [DockIconIdentity] = []
        var processes: Set<DockProcessIdentity> = []
    }

    private struct Binding {
        let icon: DockIconIdentity
        let process: DockProcessIdentity
    }

    private var dockPID: pid_t?
    private var groups: [String: Group] = [:]
    private var observedGroups: [String: Group] = [:]
    private var bindings: [String: [Binding]] = [:]

    mutating func update(dockPID: pid_t, groups next: [String: Group]) {
        if self.dockPID != dockPID {
            self = Self()
            self.dockPID = dockPID
        }

        for (path, group) in next {
            let previous = groups[path] ?? Group()
            var current = (bindings[path] ?? []).filter {
                group.icons.contains($0.icon) && group.processes.contains($0.process)
            }
            if group.icons.count == 1, let icon = group.icons.first,
               group.processes.count == 1, let process = group.processes.first {
                current = [Binding(icon: icon, process: process)]
            } else if group.icons.count == group.processes.count,
                      previous.icons.count == previous.processes.count,
                      previous.processes.isSubset(of: group.processes),
                      group.processes.count == previous.processes.count + 1,
                      previous.icons.allSatisfy({ group.icons.contains($0) }),
                      let icon = group.icons.first(where: { !previous.icons.contains($0) }),
                      let process = group.processes.subtracting(previous.processes).first {
                current.append(Binding(icon: icon, process: process))
            }
            // 已确认的绑定使剩余的一对也能唯一确定。
            let unboundIcons = group.icons.filter { icon in !current.contains { $0.icon == icon } }
            let unboundProcesses = group.processes.subtracting(current.map(\.process))
            if group.icons.count == group.processes.count, unboundIcons.count == 1, unboundProcesses.count == 1,
               let icon = unboundIcons.first, let process = unboundProcesses.first {
                current.append(Binding(icon: icon, process: process))
            }
            bindings[path] = current
            if group.icons.count == group.processes.count { groups[path] = group }
        }
        bindings = bindings.filter { next[$0.key] != nil }
        groups = groups.filter { next[$0.key] != nil }
        observedGroups = next
    }

    static func livePIDs(path: String) -> Set<pid_t> {
        Set(NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, app.bundleURL?.standardizedFileURL.path == path else { return nil }
            return app.processIdentifier
        })
    }

    func target(path: String, icon: DockIconIdentity, livePIDs: Set<pid_t>) -> DockWindowTarget {
        let group = observedGroups[path]
        if livePIDs.count > 1 || (group?.icons.count ?? 0) > 1 {
            guard dockPID == icon.dockPID,
                  let process = boundProcess(path: path, icon: icon),
                  livePIDs.contains(process.pid), process.isCurrent else { return .unresolved }
            return .instance(process)
        }
        return .product
    }

    func boundProcess(path: String, icon: DockIconIdentity) -> DockProcessIdentity? {
        bindings[path]?.first(where: { $0.icon == icon })?.process
    }

    mutating func confirm(path: String, icon: DockIconIdentity, process: DockProcessIdentity) {
        guard dockPID == icon.dockPID, let group = observedGroups[path],
              group.icons.count == group.processes.count,
              group.icons.contains(icon), group.processes.contains(process) else { return }
        var current = bindings[path] ?? []
        guard !current.contains(where: { $0.icon == icon || $0.process == process }) else { return }
        current.append(Binding(icon: icon, process: process))
        bindings[path] = current
        update(dockPID: icon.dockPID, groups: observedGroups)
    }
}
