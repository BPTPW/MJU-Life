import Foundation
import Observation

nonisolated enum RefreshSource: String, Codable {
    case launch = "应用启动"
    case foreground = "返回前台"
    case timer = "前台定时刷新"
    case background = "系统后台任务"
    case openGrades = "打开成绩页"
    case settings = "设置 · 立即同步"
    case activity = "活动页下拉"
    case messages = "消息页下拉"
    case study = "学习页下拉"
    case grades = "成绩页下拉"
    case term = "应用学期设置"

    var manual: Bool {
        switch self {
        case .launch, .foreground, .timer, .background, .openGrades: false
        case .settings, .activity, .messages, .study, .grades, .term: true
        }
    }
}

nonisolated enum RefreshOutcome: String, Codable {
    case success = "成功"
    case failed = "失败"
    case loginRequired = "需要登录"
    case signedOut = "未登录"
    case unbound = "未绑定"
    case skipped = "未执行"

    var isFailure: Bool { self == .failed || self == .loginRequired }
}

#if DEBUG
    nonisolated struct RefreshRecord: Identifiable, Codable {
        var id = UUID()
        let source: RefreshSource
        var started = Date.now
        var ended: Date?
        var status = "同步中"
        var results: [String: RefreshOutcome] = [:]

        var title: String { source.manual ? "手动同步" : "自动同步" }
    }

    @MainActor @Observable
    final class RefreshHistory {
        private let file = ProtectedFile<[RefreshRecord]>(name: "refresh-history.json")
        private(set) var records: [RefreshRecord] = []
        private(set) var saveFailed = false

        init() {
            records = (try? file.read()) ?? []
            for index in records.indices where records[index].status == "同步中" {
                records[index].status = "已中断"
            }
        }

        func begin(_ id: UUID, source: RefreshSource) {
            records.insert(RefreshRecord(id: id, source: source), at: 0)
            records = Array(records.prefix(100))
            save()
        }

        func finish(_ id: UUID, status: String, results: [String: RefreshOutcome]) {
            guard let index = records.firstIndex(where: { $0.id == id }) else { return }
            records[index].ended = .now
            records[index].status = status
            records[index].results = results
            save()
        }

        private func save() {
            do {
                try file.write(records)
                saveFailed = false
            } catch { saveFailed = true }
        }
    }
#endif
