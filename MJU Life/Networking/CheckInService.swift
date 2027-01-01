import Foundation

extension AcademicClient {
    func checkInTask(_ credentials: Credentials) async throws -> CheckInTask? {
        try await withSession(credentials) { client in
            let response = try await client.studentData(
                "rcsw/fxdk/current/task.zf",
                allowBusinessError: true
            )
            guard response.text("code") == "0" else {
                let message = response.text("msg")
                if ["暂无", "没有", "未找到", "无可", "不存在"].contains(where: message.contains),
                   message.contains("任务") { return nil }
                throw CampusError.malformed(message.isEmpty ? "暂时无法读取返校打卡任务。" : message)
            }
            guard let data = response["data"] as? JSONMap,
                  let task = data["fxdkrwglModel"] as? JSONMap,
                  !task.text("id").isEmpty else { return nil }
            let settings = try await client.studentData(
                "jqfx/v1/getCssz.zf", query: [("bizCode", "fxdk")]
            )
            guard let configuration = settings["data"] as? JSONMap else {
                throw CampusError.malformed("学工系统未返回打卡设置。")
            }
            let record = data["fxdkRecordModel"] as? JSONMap ?? [:]
            let completed = record.text("dkzt") == "1"
            let open = configuration.flag("kg") == true
            let eligible = record.text("dkzt") == "0" && ["0", "2"].contains(record.text("sfyfx"))

            var areas: [CheckInArea] = []
            if open, eligible || completed {
                let boundaries = try await client.studentData(
                    "jqfx/v1/getPzddList.zf",
                    query: [("bizCode", "fxdk"), ("currentPage", "1"), ("showCount", "99999")]
                )
                let items = (boundaries["data"] as? JSONMap)?["items"] as? [JSONMap] ?? []
                areas = items.compactMap(CheckInArea.init)
            }
            return CheckInTask(
                id: task.text("id"), title: task.text("fxdkrw"), start: task.text("dkkssj"),
                end: task.text("dkjssj"), completedAt: record.text("dksj"), completed: completed,
                allowsCheckIn: open && eligible, requiresPhoto: configuration.flag("pzkg") == true,
                photoInstructions: configuration.text("pzyq"), areas: areas
            )
        }
    }

    func submitCheckIn(_ credentials: Credentials, task: CheckInTask, address: String,
                       photo: Data?) async throws
    {
        guard !task.id.isEmpty, task.allowsCheckIn, task.isWithinWindow(at: .now), !address.isEmpty,
              !task.requiresPhoto || photo?.isEmpty == false
        else { throw CampusError.malformed("打卡信息不完整，请重新定位后再试。") }

        guard !submittingCheckIn else { throw CampusError.malformed("已有一次打卡正在提交。") }
        submittingCheckIn = true
        defer { submittingCheckIn = false }

        // Read the latest record before the write. Keep uploads and submissions outside session
        // retries.
        let stillEligible = try await withSession(credentials) { client in
            let response = try await client.studentData("rcsw/fxdk/current/task.zf")
            let data = response["data"] as? JSONMap
            let currentTask = data?["fxdkrwglModel"] as? JSONMap
            let record = data?["fxdkRecordModel"] as? JSONMap ?? [:]
            return currentTask?.text("id") == task.id && record.text("dkzt") == "0"
                && ["0", "2"].contains(record.text("sfyfx"))
        }
        guard stillEligible, task.isWithinWindow(at: .now) else {
            throw CampusError.malformed("学校已更新打卡任务或状态，请重新读取。")
        }
        var photoID = ""
        if let photo, task.requiresPhoto {
            let boundary = "MJUCheckIn-" + UUID().uuidString
            var body = Data(("--" + boundary + "\r\n"
                    + "Content-Disposition: form-data; name=\"file\"; filename=\"check-in.jpg\"\r\n"
                    + "Content-Type: image/jpeg\r\n\r\n").utf8)
            body.append(photo)
            body.append(Data(("\r\n--" + boundary + "--\r\n").utf8))
            let upload = try await studentData(
                "filemgr/file/upload.zf",
                multipart: (boundary, body)
            )
            photoID = (upload["data"] as? JSONMap)?.text("uid") ?? ""
            guard !photoID.isEmpty else { throw CampusError.malformed("照片上传后未返回文件编号。") }
        }

        let encodedAddress = try JSONEncoder().encode(address)
        let payload = [
            "rwid": task.id,
            "dkzp": photoID,
            "wz": String(decoding: encodedAddress, as: UTF8.self),
        ]
        _ = try await studentData("rcsw/fxdk/action.zf", json: JSONEncoder().encode(payload))
    }
}
