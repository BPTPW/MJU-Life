import SwiftUI
import UIKit

struct CheckInCamera: UIViewControllerRepresentable {
    let finish: (Data?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.cameraCaptureMode = .photo
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_: UIImagePickerController, context _: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate,
        UINavigationControllerDelegate
    {
        let finish: (Data?) -> Void

        init(finish: @escaping (Data?) -> Void) { self.finish = finish }

        func imagePickerControllerDidCancel(_: UIImagePickerController) { finish(nil) }

        func imagePickerController(
            _: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard let image = info[.originalImage] as? UIImage, image.size.width > 0,
                  image.size.height > 0
            else {
                finish(nil)
                return
            }
            let scale = min(1, 1000 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let jpeg = UIGraphicsImageRenderer(size: size, format: format)
                .jpegData(withCompressionQuality: 0.82) { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
            finish(jpeg)
        }
    }
}

#if DEBUG
    struct CheckInExampleCamera: View {
        let capture: () -> Void
        let cancel: () -> Void

        var body: some View {
            VStack(spacing: 22) {
                HStack {
                    Button("取消", systemImage: "xmark", action: cancel)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                    Spacer()
                }
                Spacer()
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 78, weight: .ultraLight))
                    .foregroundStyle(.white.opacity(0.75))
                    .accessibilityHidden(true)
                Text("模拟相机").font(.title2.bold())
                Text("拍照后完成本次示例打卡").foregroundStyle(.white.opacity(0.72))
                Spacer()
                Button(action: capture) {
                    Circle()
                        .fill(.white)
                        .frame(width: 58, height: 58)
                        .padding(6)
                        .background { Circle().strokeBorder(.white, lineWidth: 2) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("模拟拍照")
                .accessibilityIdentifier("checkInCapture")
            }
            .padding(28)
            .foregroundStyle(.white)
            .background(.black)
            .preferredColorScheme(.dark)
        }
    }

    #Preview("相机") {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            CheckInCamera { _ in }
        } else {
            CheckInExampleCamera(capture: {}, cancel: {})
        }
    }

    #Preview("模拟相机") { CheckInExampleCamera(capture: {}, cancel: {}) }
#endif
