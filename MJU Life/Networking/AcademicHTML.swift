import Foundation

nonisolated struct CASForm {
    let action: URL
    var fields: [String: String]

    init(html: String, page: URL) throws {
        let forms = AcademicHTML.elements("form", in: html).filter { $0.attributes["id"] == "fm1" }
        guard forms.count == 1, let form = forms.first,
              form.attributes["method"]?.lowercased() == "post"
        else { throw CampusError.verification }
        let raw = (form.attributes["action"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let target = raw.isEmpty ? page : URL(string: raw, relativeTo: page)?.absoluteURL
        guard let target, CampusHTTP.sameOrigin(target, CampusHTTP.auth),
              target.path == CampusHTTP.login.path else { throw CampusError.unsafeAddress }
        action = target

        let inputs = AcademicHTML.tags("input", in: form.contents)
        var fields: [String: String] = [:]
        for input in inputs
            where input["type"]?.lowercased() == "hidden" && input["disabled"] == nil
        {
            if let name = input["name"] { fields[name] = input["value"] ?? "" }
        }
        guard fields["execution"]?.isEmpty == false,
              inputs.contains(where: { $0["name"] == "password" })
        else { throw CampusError.verification }
        fields["_eventId"] = fields["_eventId"] ?? "submit"
        fields["rememberMe"] = "false"
        self.fields = fields
    }
}

nonisolated struct AcademicOptions: Codable, Hashable {
    var years: [Int]
    var semesters: [Semester]
    var selected: Term?

    func contains(_ term: Term) -> Bool {
        years.contains(term.year) && semesters.contains(term.semester)
    }

    static func parse(_ html: String) -> AcademicOptions? {
        let selects = AcademicHTML.elements("select", in: html)
        func values(_ key: String) -> [(String, Bool)] {
            guard let select = selects
                .first(where: { $0.attributes["name"] == key || $0.attributes["id"] == key })
            else { return [] }
            return AcademicHTML.tags("option", in: select.contents).compactMap { option in
                guard option["disabled"] == nil, let value = option["value"] else { return nil }
                return (value.trimmingCharacters(in: .whitespaces), option["selected"] != nil)
            }
        }
        let years = values("xnm")
        let semesters = values("xqm")
        let validYears = Set(years.compactMap { Int($0.0) }.filter { (1900 ... 2200).contains($0) })
        let validSemesters = Semester.allCases
            .filter { s in semesters.contains { $0.0 == s.rawValue } }
        guard !validYears.isEmpty, !validSemesters.isEmpty else { return nil }
        var selected: Term?
        if let year = years.first(where: { $0.1 }).flatMap({ Int($0.0) }),
           validYears.contains(year),
           let semester = semesters.first(where: { $0.1 }).flatMap({ Semester(rawValue: $0.0) })
        {
            selected = Term(year: year, semester: semester)
        }
        return AcademicOptions(
            years: validYears.sorted(by: >),
            semesters: validSemesters,
            selected: selected
        )
    }
}

/// Parses only the known form controls. Never runs remote scripts or renders remote HTML.
nonisolated enum AcademicHTML {
    typealias Attributes = [String: String]

    static func elements(_ tag: String, in html: String) -> [(
        attributes: Attributes,
        contents: String
    )] {
        matches("(?is)<\(tag)\\b([^>]*)>(.*?)</\(tag)\\s*>", in: html)
            .map { (attributes($0[0]), $0[1]) }
    }

    static func tags(_ tag: String, in html: String) -> [Attributes] {
        matches("(?is)<\(tag)\\b([^>]*)>", in: html).map { attributes($0[0]) }
    }

    private static func attributes(_ text: String) -> Attributes {
        let pattern = #"(?is)([a-z_:][\w:.-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>]+)))?"#
        var result: Attributes = [:]
        for row in matches(pattern, in: text) {
            let raw = row.dropFirst().joined()
            result[row[0].lowercased()] = raw
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
        }
        return result
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1 ..< match.numberOfRanges).map { index in
                guard let range = Range(match.range(at: index), in: text) else { return "" }
                return String(text[range])
            }
        }
    }
}
