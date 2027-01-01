import CoreLocation
import Foundation
@testable import MJU_Life
import Testing

struct CheckInTests {
    @Test func schoolCoordinatesAlignWithLiveLocation() throws {
        let campus = CLLocation(latitude: 26.05672, longitude: 119.19794)
        let outside = CLLocation(latitude: 26.055, longitude: 119.193)
        let circle = try #require(CheckInArea([
            "xqfs": "1", "qdfw": "100", "jtdz": #"{"lat":26.053557,"lng":119.202691}"#,
        ]))
        let polygon = try #require(CheckInArea([
            "xqfs": "2",
            "jtdz": #"[{"lat":26.0530,"lng":119.2021},{"lat":26.0542,"lng":119.2021},{"lat":26.0542,"lng":119.2033},{"lat":26.0530,"lng":119.2033}]"#,
        ]))
        let insidePoint = CheckInCoordinate.schoolCoordinate(forGPS: campus.coordinate)
        let outsidePoint = CheckInCoordinate.schoolCoordinate(forGPS: outside.coordinate)
        for area in [circle, polygon] {
            #expect(area.containsSchoolCoordinate(insidePoint))
            #expect(!area.containsSchoolCoordinate(outsidePoint))
            #expect(!area.containsSchoolCoordinate(campus.coordinate))
        }
        #expect(CheckInArea(["xqfs": "1", "qdfw": "-20", "jtdz": ["lat": 26, "lng": 119]]) == nil)
    }

    @Test func mapUsesSchoolCoordinatesWithoutShiftingBoundaries() throws {
        let circle = try #require(CheckInArea([
            "xqfs": "1", "qdfw": "100", "jtdz": ["lat": 26.053557, "lng": 119.202691],
        ]))
        let polygon = try #require(CheckInArea([
            "xqfs": "2",
            "jtdz": [["lat": 26.0530, "lng": 119.2021], ["lat": 26.0542, "lng": 119.2021],
                     ["lat": 26.0542, "lng": 119.2033]],
        ]))
        guard case let .circle(center, _) = circle, case let .polygon(vertices) = polygon else {
            Issue.record("Expected a circle and a polygon.")
            return
        }
        #expect(center.latitude == 26.053557)
        #expect(center.longitude == 119.202691)
        #expect(vertices.map(\.latitude) == [26.0530, 26.0542, 26.0542])
        #expect(vertices.map(\.longitude) == [119.2021, 119.2021, 119.2033])
    }

    @Test func mapsGPSFixToSchoolCoordinateSpace() {
        let campus = CheckInCoordinate.schoolCoordinate(forGPS: .init(latitude: 26.05663916, longitude: 119.19787570))
        let london = CheckInCoordinate.schoolCoordinate(forGPS: .init(latitude: 51.5074, longitude: -0.1278))
        #expect(abs(campus.latitude - 26.053557) < 1e-6)
        #expect(abs(campus.longitude - 119.202691) < 1e-6)
        #expect(london.latitude == 51.5074)
        #expect(london.longitude == -0.1278)
    }

    @Test(arguments: [false, true])
    func buildsSchoolSubmission(requiresPhoto: Bool) async throws {
        let transport = CheckInTransport(requiresPhoto: requiresPhoto)
        let client = AcademicClient(transport: transport, portal: .student)
        let credentials = Credentials(username: "example", password: "fixture")
        let task = try #require(try await client.checkInTask(credentials))
        #expect(task.requiresPhoto == requiresPhoto)
        #expect(task.areas.count == 1)
        #expect(task.contains(CLLocation(latitude: 26.05672, longitude: 119.19794)))
        #expect(!task.contains(CLLocation(latitude: 26.053557, longitude: 119.202691)))
        try await client.submitCheckIn(credentials, task: task, address: "闽江学院",
                                       photo: requiresPhoto ? Data("sample-photo".utf8) : nil)
        let writes = await transport.writes
        #expect(writes == (requiresPhoto ? ["upload.zf", "action.zf"] : ["action.zf"]))
    }
}

private actor CheckInTransport: HTTPTransport {
    let requiresPhoto: Bool
    private(set) var writes: [String] = []

    init(requiresPhoto: Bool) { self.requiresPhoto = requiresPhoto }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        let url = try #require(request.url)
        func reply(_ text: String, status: Int = 200, location: String? = nil) -> HTTPReply {
            HTTPReply(url: url, status: status, body: Data(text.utf8), location: location)
        }

        switch url.lastPathComponent {
        case "login":
            return reply("", status: 302, location: CampusHTTP.student.appending(path: "teacher/xtgl/index/check.zf").absoluteString)
        case "check.zf":
            return reply("<html>OK</html>")
        case "getCurrentUser.zf":
            return reply(#"{"code":0}"#)
        case "task.zf":
            #expect(request.httpMethod == "GET")
            #expect(url.path.hasSuffix("/rcsw/fxdk/current/task.zf"))
            return reply(#"{"code":0,"data":{"fxdkrwglModel":{"id":"task-1","fxdkrw":"示例任务"},"fxdkRecordModel":{"dkzt":0,"sfyfx":2}}}"#)
        case "getCssz.zf":
            #expect(url.query == "bizCode=fxdk")
            return reply(#"{"code":0,"data":{"kg":"true","pzkg":\#(requiresPhoto)}}"#)
        case "getPzddList.zf":
            #expect(url.query == "bizCode=fxdk&currentPage=1&showCount=99999")
            return reply(#"{"code":0,"data":{"items":[{"xqfs":"1","qdfw":100,"jtdz":"{\"lat\":26.053557,\"lng\":119.202691}"}]}}"#)
        case "upload.zf":
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
            let body = try String(decoding: #require(request.httpBody), as: UTF8.self)
            #expect(body.contains(#"name="file"; filename="check-in.jpg""#))
            #expect(body.contains("sample-photo"))
            writes.append("upload.zf")
            return reply(#"{"code":0,"data":{"uid":"photo-1"}}"#)
        case "action.zf":
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
            #expect(body == ["rwid": "task-1", "wz": #""闽江学院""#, "dkzp": requiresPhoto ? "photo-1" : ""])
            writes.append("action.zf")
            return reply(#"{"code":0}"#)
        default:
            return reply("", status: 404)
        }
    }
}
