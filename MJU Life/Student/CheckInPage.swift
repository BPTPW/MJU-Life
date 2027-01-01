import AVFoundation
import CoreLocation
import SwiftUI

struct CheckInPage: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var location = CheckInLocation()
    @State private var task: CheckInTask?
    @State private var loaded = false
    @State private var loading = false
    @State private var refreshTask: Task<Void, Never>?
    @State private var submitting = false
    @State private var issue: String?
    @State private var needsReload = false
    @State private var cameraPresented = false
    @State private var photo: Data?
    @State private var completion: Date?
    @State private var successCount = 0
    @State private var now = Date.now

    #if DEBUG
        @AppStorage(CheckInTask.examplePhotoKey) private var examplePhoto = false
        @State private var exampleCaptured = false
    #endif

    private var visibleLocation: CLLocation? {
        #if DEBUG
            if academic.isExample { return CheckInTask.exampleLocation }
        #endif
        return location.latest
    }

    private var status: CheckInStatus {
        guard let task else { return .unavailable }
        if let completion {
            return .completed(CampusCalendar.clock(completion))
        }
        if task.completed { return .completed(task.completedAt) }
        if !task.allowsCheckIn { return .unavailable }
        if !task.isWithinWindow(at: now) { return .outsideHours }
        if needsReload { return .needsReload }
        if task.areas.isEmpty { return .missingAreas }
        #if DEBUG
            if academic.isExample, task.contains(CheckInTask.exampleLocation) {
                return .ready
            }
        #endif
        guard let position = location.current(at: now) else { return .locating(location.issue) }
        return task.contains(position) ? .ready : .outside
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !academic.isSignedIn {
                    LoginInvitation()
                } else {
                    CheckInMap(
                        areas: task?.areas ?? [],
                        location: visibleLocation,
                        isExample: academic.isExample
                    )
                    .containerRelativeFrame(.vertical) { height, _ in max(235, height * 0.63) }
                    if !loaded || loading {
                        CheckInDetailsPlaceholder()
                    } else if let task {
                        CheckInDetails(task: task, status: status, isExample: academic.isExample)
                        if let issue { Notice(text: issue, symbol: "exclamationmark.triangle.fill")
                        }
                        if status.isLocating {
                            Button(location.needsSettings ? "打开系统设置" : "重新定位",
                                   systemImage: location.needsSettings ? "gearshape" : "location")
                            {
                                if location.needsSettings { openSettings() }
                                else { location.start() }
                            }
                            .buttonStyle(.bordered)
                        }
                    } else {
                        ContentUnavailableView(
                            issue == nil ? "暂无打卡任务" : "暂时无法读取任务",
                            systemImage: "location.slash",
                            description: Text(issue.map { $0 + "\n下拉可重试。" } ?? "下拉查看是否有新任务。")
                        )
                    }
                }
            }
            .padding(.horizontal, 19)
            .padding(.vertical, 12)
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await refresh()?.value }
        .background(Color.canvas)
        .navigationTitle("返校打卡")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let task {
                Button {
                    if needsReload { refresh() }
                    else { startCheckIn(task) }
                } label: {
                    Group {
                        if submitting {
                            HStack { ProgressView(); Text("正在打卡…") }
                        } else {
                            Label(
                                buttonTitle(for: task),
                                systemImage: needsReload ? "arrow.clockwise" :
                                    (status.isCompleted ? "checkmark.circle.fill" : task
                                        .requiresPhoto ? "camera.fill" : "location.fill")
                            )
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(.cobalt)
                .disabled(loading || submitting || (!needsReload && status != .ready))
                .accessibilityIdentifier("checkInAction")
                .padding(.horizontal, 19)
                .padding(.vertical, 10)
            } else if academic.isSignedIn && (!loaded || loading) {
                Color.clear.frame(height: 64).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .task(id: ObjectIdentifier(academic.student)) { await load() }
        .task {
            while !Task.isCancelled {
                now = .now
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .onAppear { updateLocationTracking() }
        .onDisappear {
            refreshTask?.cancel()
            refreshTask = nil
            if !cameraPresented { location.stop() }
        }
        .fullScreenCover(isPresented: $cameraPresented, onDismiss: finishCamera) {
            #if DEBUG
                if usesExampleCamera {
                    CheckInExampleCamera {
                        exampleCaptured = true
                        cameraPresented = false
                    } cancel: { cameraPresented = false }
                } else {
                    deviceCamera
                }
            #else
                deviceCamera
            #endif
        }
        .campusFeedback(.success, trigger: successCount)
    }

    #if DEBUG
        private var usesExampleCamera: Bool {
            #if targetEnvironment(simulator)
                academic.isExample && (!UIImagePickerController.isSourceTypeAvailable(.camera)
                    || ProcessInfo.processInfo.arguments.contains("--ui-test-check-in-camera"))
            #else
                false
            #endif
        }
    #endif

    private var deviceCamera: some View {
        CheckInCamera { captured in
            photo = captured
            cameraPresented = false
        }
        .ignoresSafeArea()
    }

    private func buttonTitle(for task: CheckInTask) -> String {
        if needsReload { return "查看最新打卡状态" }
        if status.isCompleted { return "已打卡" }
        return task.requiresPhoto ? "拍照打卡" : "立即打卡"
    }

    private func updateLocationTracking() {
        if !academic.isExample, let task, task.allowsCheckIn, !task.completed, !task.areas.isEmpty,
           completion == nil
        {
            location.start()
        } else {
            location.stop()
        }
    }

    @discardableResult
    private func refresh() -> Task<Void, Never>? {
        guard refreshTask == nil, !loading, !submitting, academic.isSignedIn else { return nil }
        let task = Task {
            await load()
            if !Task.isCancelled { refreshTask = nil }
        }
        refreshTask = task
        return task
    }

    private func load() async {
        guard !Task.isCancelled, academic.isSignedIn, !loading, !submitting else { return }
        loading = true
        issue = nil
        defer {
            loading = false
            if !Task.isCancelled { loaded = true }
        }
        #if DEBUG
            if academic.isExample {
                if ProcessInfo.processInfo.arguments.contains("--ui-test-check-in-loading") {
                    try? await Task.sleep(for: .seconds(2.5))
                    guard !Task.isCancelled else { return }
                }
                task = CheckInTask.example(requiresPhoto: examplePhoto)
                needsReload = false
                return
            }
        #endif
        do {
            let client = academic.student
            let credentials = try await academic.studentCredentials()
            let result = try await client.checkInTask(credentials)
            try Task.checkCancellation()
            guard client === academic.student else { return }
            task = result
            completion = nil
            needsReload = false
            now = .now
            updateLocationTracking()
        } catch {
            if !Task.isCancelled {
                task = nil
                location.stop()
                issue = AcademicStore.explain(error)
            }
        }
    }

    private func startCheckIn(_ task: CheckInTask) {
        guard status == .ready, !submitting else { return }
        issue = nil
        if task.requiresPhoto {
            #if DEBUG
                if usesExampleCamera {
                    cameraPresented = true
                    return
                }
            #endif
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                issue = "此设备没有可用的相机。"
                return
            }
            submitting = true
            Task {
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                submitting = false
                if allowed, status == .ready { cameraPresented = true }
                if !allowed { issue = "请在系统设置中允许使用相机后重试。" }
            }
        } else {
            submit(task, photo: nil)
        }
    }

    private func finishCamera() {
        guard let task else { return }
        #if DEBUG
            if exampleCaptured {
                exampleCaptured = false
                submit(task, photo: nil)
                return
            }
        #endif
        if let captured = photo {
            photo = nil
            submit(task, photo: captured)
        }
    }

    private func submit(_ task: CheckInTask, photo: Data?) {
        guard !submitting, completion == nil else { return }
        #if DEBUG
            if academic.isExample {
                complete()
                return
            }
        #endif
        let date = Date.now
        guard task.isWithinWindow(at: date), let fix = location.current(at: date),
              task.contains(fix)
        else {
            now = date
            issue = "当前位置或打卡时段已变化，请检查后重试。"
            return
        }
        submitting = true
        issue = nil
        Task {
            defer { submitting = false }
            do {
                let client = academic.student
                let credentials = try await academic.studentCredentials()
                let address = try await CheckInLocation.address(for: fix)
                guard client === academic.student else { return }
                let date = Date.now
                guard task.isWithinWindow(at: date), let current = location.current(at: date),
                      current.distance(from: fix) <= 50,
                      task.contains(current)
                else {
                    now = date
                    issue = "定位已变化，请重新打卡。"
                    return
                }
                needsReload = true
                try await client.submitCheckIn(
                    credentials,
                    task: task,
                    address: address,
                    photo: photo
                )
                needsReload = false
                complete()
            } catch {
                if !Task.isCancelled {
                    issue = needsReload ? "未能确认打卡结果，请先查看最新状态。\n" + AcademicStore.explain(error)
                        : AcademicStore.explain(error)
                }
            }
        }
    }

    private func complete() {
        location.stop()
        withAnimation(.campus(reduceMotion)) { completion = .now }
        successCount += 1
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}

#if DEBUG
    #Preview { NavigationStack { CheckInPage() }.exampleEnvironment() }
#endif
