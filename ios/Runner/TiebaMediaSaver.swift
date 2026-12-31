import Flutter
import Photos
import UIKit

/// `frosted/media`：把图片与视频写入 iOS 系统相册。
///
/// 静图按原始字节写入 `.photo` 资源（保留 JPEG/PNG/GIF/WebP 原始格式与动图）；
/// 视频用 `creationRequestForAssetFromVideo` 写入 `.video` 资源，并在 `performChanges`
/// 完成后才回传 Dart，确保 Dart 删除临时文件前 PhotoKit 已完成拷贝。
final class TiebaMediaSaver: NSObject {
  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "frosted/media",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      // 强引用 self：通道存活期间回调闭包要一直持有本对象。
      self.handle(call, result: result)
    }
  }

  private func handle(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "saveImage":
      guard let typed = args["bytes"] as? FlutterStandardTypedData,
        !typed.data.isEmpty
      else {
        fail(result, "save_failed", "图片内容为空")
        return
      }
      let name = (args["name"] as? String)?.trimmingCharacters(
        in: .whitespacesAndNewlines
      )
      saveImage(data: typed.data, name: name, result: result)

    case "saveVideo":
      guard let path = args["path"] as? String,
        !path.isEmpty,
        let size = fileSize(atPath: path),
        size > 0
      else {
        fail(result, "save_failed", "视频文件为空")
        return
      }
      saveVideo(atPath: path, result: result)

    case "compressImage":
      guard let path = args["path"] as? String, !path.isEmpty else {
        result(nil)
        return
      }
      let saveOrigin = args["saveOrigin"] as? Bool ?? false
      let defaultLimit = saveOrigin ? 10 * 1024 * 1024 : 5 * 1024 * 1024
      let maxBytes = max(1024, args["maxBytes"] as? Int ?? defaultLimit)
      DispatchQueue.global(qos: .userInitiated).async {
        let compressed = self.compressImageForUpload(
          atPath: path,
          saveOrigin: saveOrigin,
          maxBytes: maxBytes
        )
        DispatchQueue.main.async {
          result(compressed)
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func saveImage(
    data: Data,
    name: String?,
    result: @escaping FlutterResult
  ) {
    authorizeAdd { granted in
      guard granted else {
        self.fail(result, "permission_denied", "未授予相册写入权限")
        return
      }
      var assetIdentifier: String?
      self.performChanges(result, identifier: { assetIdentifier }) {
        let options = PHAssetResourceCreationOptions()
        if let name = name, !name.isEmpty {
          options.originalFilename = name
        }
        let request = PHAssetCreationRequest.forAsset()
        request.addResource(with: .photo, data: data, options: options)
        assetIdentifier = request.placeholderForCreatedAsset?.localIdentifier
      }
    }
  }

  private func saveVideo(atPath path: String, result: @escaping FlutterResult) {
    authorizeAdd { granted in
      guard granted else {
        self.fail(result, "permission_denied", "未授予相册写入权限")
        return
      }
      var assetIdentifier: String?
      self.performChanges(result, identifier: { assetIdentifier }) {
        let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(
          atFileURL: URL(fileURLWithPath: path)
        )
        assetIdentifier = request?.placeholderForCreatedAsset?.localIdentifier
      }
    }
  }

  private func authorizeAdd(_ done: @escaping (Bool) -> Void) {
    let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
    if status == .authorized || status == .limited {
      done(true)
      return
    }
    if status == .denied || status == .restricted {
      done(false)
      return
    }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
      done(newStatus == .authorized || newStatus == .limited)
    }
  }

  /// PhotoKit 的变更回调在后台队列；统一回主线程再回传 FlutterResult。
  private func performChanges(
    _ result: @escaping FlutterResult,
    identifier: @escaping () -> String?,
    _ changes: @escaping () -> Void
  ) {
    PHPhotoLibrary.shared().performChanges(changes) { success, error in
      DispatchQueue.main.async {
        if success {
          result(identifier() ?? "ph://saved")
        } else {
          result(
            FlutterError(
              code: "save_failed",
              message: error?.localizedDescription ?? "保存失败",
              details: nil
            )
          )
        }
      }
    }
  }

  private func fail(
    _ result: @escaping FlutterResult,
    _ code: String,
    _ message: String
  ) {
    DispatchQueue.main.async {
      result(FlutterError(code: code, message: message, details: nil))
    }
  }

  private func compressImageForUpload(
    atPath path: String,
    saveOrigin: Bool,
    maxBytes: Int
  ) -> [String: Any]? {
    let url = URL(fileURLWithPath: path)
    guard let data = try? Data(contentsOf: url), !data.isEmpty else {
      return nil
    }
    if isGifData(data) { return nil }
    if saveOrigin && data.count <= maxBytes { return nil }
    guard let image = UIImage(data: data) else { return nil }

    var working = normalizeOrientation(image)
    var jpeg = working.jpegData(compressionQuality: 0.95)
    if let current = jpeg, current.count > maxBytes {
      let maxEdge = max(working.size.width, working.size.height)
      if maxEdge > 1080 {
        let scale = 1080.0 / maxEdge
        let newSize = CGSize(
          width: max(1, (working.size.width * scale).rounded()),
          height: max(1, (working.size.height * scale).rounded())
        )
        working = resize(working, to: newSize)
        jpeg = working.jpegData(compressionQuality: 0.95)
      }
      for quality in [CGFloat(0.85), CGFloat(0.75), CGFloat(0.65)] {
        if let current = jpeg, current.count <= maxBytes { break }
        jpeg = working.jpegData(compressionQuality: quality)
      }
    }
    guard let finalData = jpeg, !finalData.isEmpty else { return nil }

    let uploadDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("upload", isDirectory: true)
    try? FileManager.default.createDirectory(
      at: uploadDir,
      withIntermediateDirectories: true
    )
    let cutoff = Date().addingTimeInterval(-10 * 60)
    if let entries = try? FileManager.default.contentsOfDirectory(
      at: uploadDir,
      includingPropertiesForKeys: [.contentModificationDateKey]
    ) {
      for entry in entries {
        if let date = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?
          .contentModificationDate,
          date < cutoff
        {
          try? FileManager.default.removeItem(at: entry)
        }
      }
    }
    let outURL = uploadDir.appendingPathComponent("upload_\(UUID().uuidString).jpg")
    do {
      try finalData.write(to: outURL, options: .atomic)
    } catch {
      return nil
    }
    let outW = max(1, Int((working.size.width * working.scale).rounded()))
    let outH = max(1, Int((working.size.height * working.scale).rounded()))
    return [
      "path": outURL.path,
      "width": outW,
      "height": outH,
      "size": finalData.count,
    ]
  }

  private func isGifData(_ data: Data) -> Bool {
    guard data.count >= 6 else { return false }
    let bytes = [UInt8](data.prefix(6))
    return bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 &&
      bytes[3] == 0x38 && (bytes[4] == 0x37 || bytes[4] == 0x39) &&
      bytes[5] == 0x61
  }

  private func normalizeOrientation(_ image: UIImage) -> UIImage {
    if image.imageOrientation == .up { return image }
    return resize(image, to: image.size)
  }

  private func resize(_ image: UIImage, to size: CGSize) -> UIImage {
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1.0
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
  }

  private func fileSize(atPath path: String) -> UInt64? {
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
      let size = attributes[.size] as? NSNumber
    else {
      return nil
    }
    return size.uint64Value
  }
}
