import Foundation
import Observation
import UserNotifications

nonisolated struct PowerThreshold: Codable {
    var room: DormRoom?
    var low = false

    mutating func check(_ reading: PowerReading) -> CampusMessage? {
        let notify = reading.remaining <= 30 && (room != reading.room || !low)
        room = reading.room
        low = reading.remaining <= 30
        guard notify else { return nil }
        return CampusMessage(
            category: .power, title: "电量预警",
            body: "\(reading.room.name) 剩余 \(reading.remaining.formatted()) 度，请及时充值。"
        )
    }
}

@Observable @MainActor
final class Inbox {
    private nonisolated struct Archive: Codable {
        var owner: String?
        var messages: [CampusMessage] = []
        var imported = false
        var threshold = PowerThreshold()
        var lastAttempt: [String: Date]?
        var lastSuccess: Date?
    }

    private var archive = Archive()
    private let file: ProtectedFile<Archive>
    private var persistent = false
    private(set) var error: String?
    var messages: [CampusMessage] { archive.messages }
    var unread: Int { messages.count(where: \.unread) }

    init(directory: URL? = nil) {
        file = directory.map { ProtectedFile(name: "messages.json", directory: $0) }
            ?? ProtectedFile(name: "messages.json")
    }

    func restore(owner: String?, persistent: Bool) {
        self.persistent = persistent
        archive = persistent ? (try? file.read()) ?? Archive() : Archive()
        if owner != archive.owner {
            archive.messages.removeAll { $0.category != .power }
            archive.owner = owner
            archive.imported = false
            archive.lastAttempt = nil
            archive.lastSuccess = nil
            save()
        }
    }

    func lastAttempt(_ work: RefreshWork) -> Date? {
        archive.lastAttempt?[work.rawValue] ?? archive.lastSuccess
    }

    func recordAttempt(_ work: Set<RefreshWork>, at date: Date) {
        guard !work.isEmpty else { return }
        var dates = archive.lastAttempt ?? [:]
        for item in work {
            dates[item.rawValue] = date
        }
        archive.lastAttempt = dates
        save()
    }

    /// Keep the red dots for this visit while persisting the read state immediately.
    @discardableResult
    func markAllRead() -> Set<String> {
        var ids = Set<String>()
        for index in archive.messages.indices where archive.messages[index].unread {
            ids.insert(archive.messages[index].id)
            archive.messages[index].unread = false
        }
        if !ids.isEmpty { save() }
        return ids
    }

    func power(_ reading: PowerReading?) {
        guard let reading else {
            archive.threshold = PowerThreshold()
            save()
            return
        }
        if let message = archive.threshold.check(reading) { append([message]) } else { save() }
    }

    func receive(_ notices: [StudentNotice]) {
        let first = !archive.imported
        archive.imported = true
        var known = Set(archive.messages.map(\.id))
        var fresh: [CampusMessage] = []
        for notice in notices {
            let id = "student-" + notice.id
            if known.insert(id).inserted {
                fresh.append(
                    CampusMessage(
                        id: id, category: .student, title: notice.title,
                        body: notice.text, date: notice.date, unread: notice.unread
                    )
                )
            } else if !notice.unread,
                      let index = archive.messages.firstIndex(where: { $0.id == id })
            {
                archive.messages[index].unread = false
            }
        }
        append(fresh, notify: !first)
    }

    func append(_ incoming: [CampusMessage], notify: Bool = true) {
        archive.messages.insert(contentsOf: incoming, at: 0)
        archive.messages.sort { $0.date > $1.date }
        save()
        guard persistent, notify, error == nil else { return }
        for item in incoming where item.unread {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body.isEmpty ? item.category.rawValue + "有新消息" : item.body
            content.sound = .default
            content.userInfo = ["inbox": item.id]
            UNUserNotificationCenter.current().add(.init(
                identifier: item.id,
                content: content,
                trigger: nil
            ))
                { _ in }
        }
    }

    func updateBadge() {
        guard persistent else { return }
        UNUserNotificationCenter.current().setBadgeCount(unread) { _ in }
    }

    private func save() {
        guard persistent else { return }
        do {
            try file.write(archive)
            updateBadge()
            error = nil
        } catch { self.error = "消息未能存入本机。" }
    }
}
