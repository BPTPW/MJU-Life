import Foundation

nonisolated enum GradeChanges {
    private static func published(_ grade: Grade) -> Bool {
        !["", "-", "—", "--", "待公布", "未公布", "暂无成绩"].contains(grade.score)
    }

    static func messages(from previous: [Grade]?, to current: [Grade],
                         term: Term) -> [CampusMessage]
    {
        // Nil means no successful query for this term yet. An empty list is a valid baseline.
        guard let previous else { return [] }
        func key(_ grade: Grade) -> String {
            grade.code.isEmpty ? "title:" + grade.title : "code:" + grade.code
        }
        var prior = Dictionary(grouping: previous.filter(published), by: key)
        var unmatched: [Grade] = []
        for grade in current where published(grade) {
            let id = key(grade)
            if let match = prior[id]?.firstIndex(where: { $0.score == grade.score }) {
                prior[id]?.remove(at: match)
            } else {
                unmatched.append(grade)
            }
        }
        // An amended score for an existing record isn't another publication.
        return unmatched.compactMap { grade in
            if prior[key(grade)]?.popLast() != nil { return nil }
            let details = [
                term.label,
                "成绩 " + grade.score,
                grade.points.isEmpty ? "" : "绩点 " + grade.points,
            ]
            return CampusMessage(
                category: .grade, title: "成绩公布 · " + grade.title,
                body: details.filter { !$0.isEmpty }.joined(separator: " · ")
            )
        }
    }
}
