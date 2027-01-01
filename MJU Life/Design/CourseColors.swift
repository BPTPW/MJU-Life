import SwiftUI

nonisolated extension AcademicSchedule {
    mutating func assignCourseColors(previous: [String: Int] = [:]) {
        courseColors = resolvedCourseColors(previous: previous)
    }

    fileprivate func resolvedCourseColors(previous: [String: Int]) -> [String: Int] {
        let keys = Set((courses + extras).map(\.colorKey))
        var colors = previous
        var used = Set(previous.values)
        var active = Set(keys.compactMap { previous[$0] }.map { $0 % CourseColor.hues })

        // 只给新课选色。按固定顺序处理，避免接口返回顺序影响结果。
        for key in keys.sorted() where colors[key] == nil {
            let seed = CourseColor.seed(for: key)
            let index = CourseColor.pick(seed: seed, used: used, active: active)
            colors[key] = index
            used.insert(index)
            active.insert(index % CourseColor.hues)
        }
        return colors
    }
}

private nonisolated enum CourseColor {
    static let hues = 180
    static let count = hues * 8

    static func seed(for key: String) -> Int {
        // FNV-1a 不受 Swift 每次启动时随机化的 hashValue 影响。
        let hash = key.precomposedStringWithCanonicalMapping
            .utf8
            .reduce(UInt64(14_695_981_039_346_656_037)) {
                ($0 ^ UInt64($1)) &* 1_099_511_628_211
            }
        return Int(hash % UInt64(count))
    }

    static func pick(seed: Int, used: Set<Int>, active: Set<Int>) -> Int {
        // 步长与色数互质，能遍历全部配色。优先让本学期的色相相隔至少 16°。
        for gap in [8, 5, 3, 1, 0] {
            var blocked = Set<Int>()
            if gap > 0 {
                for hue in active {
                    for delta in (1 - gap) ..< gap {
                        blocked.insert((hue + delta + hues) % hues)
                    }
                }
            }
            guard blocked.count < hues else { continue }
            for offset in 0 ..< count {
                let index = (seed + offset * 71) % count
                if !used.contains(index), !blocked.contains(index % hues) {
                    return index
                }
            }
        }
        return seed
    }
}

extension AcademicSchedule {
    func color(for course: Course) -> Swatch {
        let key = course.colorKey
        let index = courseColors?[key] ?? resolvedCourseColors(previous: courseColors ?? [:])[key]
            ?? CourseColor.seed(for: key)
        return Swatch(courseIndex: index)
    }
}

private extension Swatch {
    init(courseIndex: Int) {
        let hue = CGFloat(courseIndex % CourseColor.hues) / CGFloat(CourseColor.hues)
        let tone = CGFloat(courseIndex / CourseColor.hues) / 7
        // 黄绿区域的视觉亮度更高，浅色模式下压低文字亮度。
        let green = min(1, max(0, min(hue * 6, 4 - hue * 6)))
        let dayInk = 0.68 - 0.29 * green
        let daySaturation = 0.14 + 0.07 * tone
        let nightBrightness = 0.32 + 0.055 * tone
        fill = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(hue: hue, saturation: 0.5, brightness: nightBrightness, alpha: 1)
            }
            return UIColor(hue: hue, saturation: daySaturation, brightness: 0.99, alpha: 1)
        })
        ink = Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(hue: hue, saturation: 0.29 + 0.07 * tone, brightness: 1, alpha: 1)
            }
            return UIColor(hue: hue, saturation: 0.83, brightness: dayInk, alpha: 1)
        })
    }
}
