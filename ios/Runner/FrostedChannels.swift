import Flutter
import Photos
import UIKit
import WebKit

@MainActor
final class FrostedChannels: NSObject, @preconcurrency FlutterStreamHandler {
  private let tiebaURL = URL(string: "https://tieba.baidu.com")!
  private let cookieURLs = [
    URL(string: "https://passport.baidu.com")!,
    URL(string: "https://wappass.baidu.com")!,
    URL(string: "https://c.tieba.baidu.com")!,
    URL(string: "https://tieba.baidu.com")!,
  ]
  private let officialSchemes = ["com.baidu.tieba", "tiebaclient"]
  private var initialLink: String?
  private var queuedLinks: [String] = []
  private var linkSink: FlutterEventSink?

  func register(with messenger: FlutterBinaryMessenger) {
    let handlers: [(String, FlutterMethodCallHandler)] = [
      ("cookies", handleCookies),
      ("media", handleMedia),
      ("browser", handleBrowser),
      ("share", handleShare),
      ("official", handleOfficial),
    ]
    for (name, handler) in handlers {
      FlutterMethodChannel(name: "frosted/\(name)", binaryMessenger: messenger)
        .setMethodCallHandler(handler)
    }
    FlutterEventChannel(name: "frosted/deeplink", binaryMessenger: messenger)
      .setStreamHandler(self)
  }

  func receiveLinks(_ urls: [URL], initial: Bool = false) {
    for url in urls where isTiebaLink(url) {
      if initial && initialLink == nil {
        initialLink = url.absoluteString
      } else if let linkSink {
        linkSink(url.absoluteString)
      } else {
        queuedLinks.append(url.absoluteString)
      }
    }
  }

  // The event channel uses Flutter's default main-thread task queue.
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    linkSink = events
    queuedLinks.forEach { events($0) }
    queuedLinks.removeAll()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    linkSink = nil
    return nil
  }

  private func isTiebaLink(_ url: URL) -> Bool {
    switch url.scheme?.lowercased() {
    case "tieba", "com.baidu.tieba":
      return true
    case "http", "https":
      let host = url.host?.lowercased() ?? ""
      return ["tieba.baidu.com", "tiebac.baidu.com", "wapp.baidu.com"].contains(host)
        || host.hasSuffix(".tieba.baidu.com")
    default:
      return false
    }
  }

  private func handleCookies(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let dataStore = WKWebsiteDataStore.default()
    let store = dataStore.httpCookieStore
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "read":
      store.getAllCookies { cookies in
        var merged: [String: String] = [:]
        for url in self.cookieURLs {
          for cookie in self.cookies(cookies, matching: url) {
            merged[cookie.name] = cookie.value
          }
        }
        result(merged)
      }
    case "readRaw":
      let url = (arguments["url"] as? String).flatMap(URL.init(string:)) ?? tiebaURL
      store.getAllCookies { cookies in
        let pairs = self.cookies(cookies, matching: url).map { "\($0.name)=\($0.value)" }
        result(pairs.joined(separator: "; "))
      }
    case "inject":
      let values = arguments["cookies"] as? [String: String] ?? [:]
      Task { @MainActor in
        for (name, value) in values where !name.isEmpty && !value.isEmpty {
          for domain in [".baidu.com", ".tieba.baidu.com"] {
            let properties: [HTTPCookiePropertyKey: Any] = [
              .name: name, .value: value, .domain: domain, .path: "/", .secure: "TRUE",
            ]
            if let cookie = HTTPCookie(properties: properties) {
              await store.setCookie(cookie)
            }
          }
        }
        result(nil)
      }
    case "clear":
      dataStore.removeData(
        ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
        modifiedSince: .distantPast
      ) {
        result(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func cookies(_ cookies: [HTTPCookie], matching url: URL) -> [HTTPCookie] {
    guard let host = url.host?.lowercased() else { return [] }
    let path = url.path.isEmpty ? "/" : url.path
    let isSecure = url.scheme?.lowercased() == "https"
    let now = Date()
    // The Dart caller keeps the last value for a duplicate name. More specific cookies come last.
    return cookies.filter { cookie in
      let domain = cookie.domain.lowercased()
      let bareDomain = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
      let domainMatches = host == bareDomain || (domain.hasPrefix(".") && host.hasSuffix(domain))
      let pathMatches = path == cookie.path
        || path.hasPrefix(cookie.path.hasSuffix("/") ? cookie.path : cookie.path + "/")
      return domainMatches && pathMatches && (!cookie.isSecure || isSecure)
        && (cookie.expiresDate.map { $0 > now } ?? true)
    }.sorted { lhs, rhs in
      let lhsDomainLength = lhs.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).count
      let rhsDomainLength = rhs.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).count
      if lhsDomainLength != rhsDomainLength { return lhsDomainLength < rhsDomainLength }
      if lhs.path.count != rhs.path.count { return lhs.path.count < rhs.path.count }
      return lhs.domain.hasPrefix(".") && !rhs.domain.hasPrefix(".")
    }
  }

  private func handleMedia(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    let name = arguments["name"] as? String
    switch call.method {
    case "saveImage":
      guard let bytes = (arguments["bytes"] as? FlutterStandardTypedData)?.data, !bytes.isEmpty
      else {
        result(FlutterError(code: "save_failed", message: "图片内容为空", details: nil))
        return
      }
      saveToPhotos(resource: .photo, name: name, contents: .data(bytes), result: result)
    case "saveVideo":
      guard let path = arguments["path"] as? String, !path.isEmpty,
        FileManager.default.isReadableFile(atPath: path)
      else {
        result(FlutterError(code: "save_failed", message: "无法读取视频", details: nil))
        return
      }
      saveToPhotos(
        resource: .video, name: name, contents: .file(URL(fileURLWithPath: path)), result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private enum PhotoContents {
    case data(Data)
    case file(URL)
  }

  private func saveToPhotos(
    resource: PHAssetResourceType,
    name: String?,
    contents: PhotoContents,
    result: @escaping FlutterResult
  ) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async {
          result(FlutterError(code: "permission_denied", message: "未授予添加照片的权限", details: nil))
        }
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          var identifier: String?
          try PHPhotoLibrary.shared().performChangesAndWait {
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = name
            let request = PHAssetCreationRequest.forAsset()
            switch contents {
            case .data(let bytes):
              request.addResource(with: resource, data: bytes, options: options)
            case .file(let url):
              request.addResource(with: resource, fileURL: url, options: options)
            }
            identifier = request.placeholderForCreatedAsset?.localIdentifier
          }
          DispatchQueue.main.async {
            if let identifier {
              result(identifier)
            } else {
              result(FlutterError(code: "save_failed", message: "无法获取相册项目", details: nil))
            }
          }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "save_failed", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private func handleBrowser(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "open":
      let rawURL = (call.arguments as? [String: String])?["url"] ?? ""
      guard let url = URL(string: rawURL), url.host != nil,
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
      else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { result($0) }
    case "initialLink":
      result(initialLink)
      initialLink = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleOfficial(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let availableURL = officialSchemes.compactMap { URL(string: "\($0)://") }
      .first(where: UIApplication.shared.canOpenURL)
    switch call.method {
    case "installed":
      result(availableURL != nil)
    case "open":
      let rawURL = (call.arguments as? [String: String])?["uri"] ?? ""
      let url = rawURL.isEmpty ? availableURL : URL(string: rawURL)
      guard let url, officialSchemes.contains(url.scheme?.lowercased() ?? ""),
        UIApplication.shared.canOpenURL(url)
      else {
        result(false)
        return
      }
      UIApplication.shared.open(url, options: [:]) { result($0) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleShare(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "shareText":
      guard let text = arguments["text"] as? String,
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        result(false)
        return
      }
      let source = ShareText(text: text, subject: arguments["subject"] as? String)
      result(presentShareSheet(items: [source]))
    case "shareImage":
      guard let bytes = (arguments["bytes"] as? FlutterStandardTypedData)?.data, !bytes.isEmpty
      else {
        result(FlutterError(code: "share_failed", message: "图片内容为空", details: nil))
        return
      }
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        UUID().uuidString, isDirectory: true)
      let name = ((arguments["name"] as? String) ?? "image.jpg") as NSString
      let filename = [".", "..", "/", ""].contains(name.lastPathComponent)
        ? "image.jpg" : name.lastPathComponent
      do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent(filename)
        try bytes.write(to: fileURL, options: .atomic)
        let presented = presentShareSheet(items: [fileURL], temporaryDirectory: directory)
        if !presented { try? FileManager.default.removeItem(at: directory) }
        result(presented)
      } catch {
        try? FileManager.default.removeItem(at: directory)
        result(FlutterError(code: "share_failed", message: error.localizedDescription, details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func presentShareSheet(
    items: [Any], temporaryDirectory: URL? = nil
  ) -> Bool {
    let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }?.keyWindow
    guard var presenter = window?.rootViewController else { return false }
    while let presented = presenter.presentedViewController {
      presenter = presented
    }
    guard let view = presenter.viewIfLoaded, view.window != nil, !presenter.isBeingDismissed
    else { return false }

    let shareSheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
    if let temporaryDirectory {
      shareSheet.completionWithItemsHandler = { _, _, _, _ in
        try? FileManager.default.removeItem(at: temporaryDirectory)
      }
    }
    shareSheet.popoverPresentationController?.sourceView = view
    shareSheet.popoverPresentationController?.sourceRect = CGRect(
      x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    presenter.present(shareSheet, animated: true)
    return true
  }
}

private final class ShareText: NSObject, UIActivityItemSource {
  let text: String
  let subject: String?

  init(text: String, subject: String?) {
    self.text = text
    self.subject = subject
  }

  func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController)
    -> Any
  {
    text
  }

  func activityViewController(
    _ activityViewController: UIActivityViewController,
    itemForActivityType activityType: UIActivity.ActivityType?
  ) -> Any? {
    text
  }

  func activityViewController(
    _ activityViewController: UIActivityViewController,
    subjectForActivityType activityType: UIActivity.ActivityType?
  ) -> String {
    subject ?? ""
  }
}
