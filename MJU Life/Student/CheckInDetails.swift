import SwiftUI

enum CheckInStatus: Equatable {
    case ready, outside, locating(String?), completed(String), unavailable, outsideHours, missingAreas, needsReload

    var isLocating: Bool {
        if case .locating = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .ready: "已在打卡范围内"
        case .outside: "当前不在打卡范围内"
        case let .locating(issue): issue == nil ? "正在获取位置" : "定位未就绪"
        case .completed: "打卡成功"
        case .unavailable: "当前不可打卡"
        case .outsideHours: "当前不在打卡时段"
        case .missingAreas: "暂未取得打卡范围"
        case .needsReload: "打卡状态待确认"
        }
    }

    var detail: String? {
        switch self {
        case .outside: "到达地图标记的区域后即可打卡。"
        case let .locating(issue): issue
        case let .completed(time): time.isEmpty ? nil : "打卡时间  \(time)"
        case .missingAreas: "请重新读取任务，获取学校设置的打卡范围。"
        default: nil
        }
    }

    var symbol: String {
        switch self {
        case .ready: "location.fill"
        case .completed: "checkmark"
        case .outside, .missingAreas: "location.slash"
        case .locating: "location"
        case .outsideHours: "clock"
        case .unavailable, .needsReload: "info"
        }
    }

    var swatch: Swatch {
        switch self {
        case .ready, .completed: .mint
        case .outside, .outsideHours, .missingAreas, .needsReload: .amber
        case .locating, .unavailable: .slate
        }
    }
}

struct CheckInDetails: View {
    let task: CheckInTask
    let status: CheckInStatus
    let isExample: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 5) {
                #if DEBUG
                    if isExample {
                        Text("示例任务")
                            .font(.caption.bold())
                            .foregroundStyle(Color.cobalt)
                    }
                #endif
                Text(task.title.isEmpty ? "返校打卡" : task.title)
                    .font(.title2.bold())
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                if !task.start.isEmpty && !task.end.isEmpty {
                    Label("\(task.start) 至 \(task.end)", systemImage: "clock")
                        .font(.footnote)
                        .foregroundStyle(Color.muted)
                        .monospacedDigit()
                }
                if task.requiresPhoto && !status.isCompleted {
                    Label(task.photoInstructions.isEmpty ? "本次打卡需要现场拍照" : task.photoInstructions,
                          systemImage: "camera")
                        .font(.footnote)
                        .foregroundStyle(Color.muted)
                }
            }
            Divider()
            HStack(spacing: 10) {
                IconTile(name: status.symbol, swatch: status.swatch, size: 37)
                VStack(alignment: .leading, spacing: 3) {
                    Text(status.title).font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .accessibilityIdentifier("checkInStatus")
                    if let detail = status.detail {
                        Text(detail).font(.footnote).foregroundStyle(Color.muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .campusCard()
    }
}

#if DEBUG
#Preview {
    CheckInDetails(task: .example(requiresPhoto: true), status: .ready, isExample: true).padding()
}
#endif
