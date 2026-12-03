import Flutter
import UIKit
import Photos
import AVFoundation
import UserNotifications
import StoreKit
import UniformTypeIdentifiers

// Photos의 원본 데이터 요청을 중단하고 불완전한 임시 사본을 정리한다.
private final class AnalysisCopy {
  private let lock = NSLock()
  private var canceled = false
  private var requestID: PHAssetResourceDataRequestID?
  private var handle: FileHandle?
  private var failed = false

  init(handle: FileHandle) { self.handle = handle }

  func setRequest(_ id: PHAssetResourceDataRequestID) {
    lock.lock()
    requestID = id
    let cancelNow = canceled
    lock.unlock()
    if cancelNow { PHAssetResourceManager.default().cancelDataRequest(id) }
  }

  func cancel() {
    lock.lock()
    canceled = true
    let id = requestID
    lock.unlock()
    if let id = id { PHAssetResourceManager.default().cancelDataRequest(id) }
  }

  func write(_ data: Data) {
    lock.lock()
    defer { lock.unlock() }
    guard !canceled, !failed, let handle = handle else { return }
    do { try handle.write(contentsOf: data) } catch { failed = true }
  }

  func finish(_ error: Error?) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    do { try handle?.close() } catch { failed = true }
    handle = nil
    return error == nil && !canceled && !failed
  }
}


// 사용자 선택 원본만 읽고, PhotoKit 네트워크 요청을 허용하지 않는다.
private final class MediaCopyEngine {
  private var generation = 0
  private var request: PHImageRequestID?
  private var session: AVAssetExportSession?
  private var output: URL?
  private var completion: FlutterResult?
  private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("swipe-copies", isDirectory: true)

  func clearStale() { try? FileManager.default.removeItem(at: directory) }

  func jpegSource(_ id: String, _ result: @escaping FlutterResult) {
    guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
          asset.mediaType == .image, !asset.mediaSubtypes.contains(.photoLive),
          !asset.mediaSubtypes.contains(.photoHDR), asset.burstIdentifier == nil,
          asset.pixelWidth * asset.pixelHeight <= 24_000_000 else { result(nil); return }
    let resources = PHAssetResource.assetResources(for: asset)
    guard resources.count == 1, let resource = resources.first,
          resource.type == .photo, resource.uniformTypeIdentifier == "public.jpeg" else { result(nil); return }
    let options = PHImageRequestOptions()
    options.version = .original
    options.isNetworkAccessAllowed = false
    options.deliveryMode = .highQualityFormat
    PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
      if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
      let value = data.flatMap { $0.count <= 16 * 1024 * 1024 ? FlutterStandardTypedData(bytes: $0) : nil }
      DispatchQueue.main.async { result(value) }
    }
  }

  func video(_ id: String, height: Int, result: @escaping FlutterResult) {
    guard completion == nil, [720,1080].contains(height),
          let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
          asset.mediaType == .video, asset.mediaSubtypes.rawValue == 0,
          asset.duration > 0, asset.duration <= 900, max(asset.pixelWidth, asset.pixelHeight) <= 4096 else { result(nil); return }
    let resources = PHAssetResource.assetResources(for: asset)
    guard resources.count == 1, resources.first?.type == .video else { result(nil); return }
    do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
    catch { result(nil); return }
    generation += 1
    let token = generation
    let file = directory.appendingPathComponent(UUID().uuidString + ".mp4")
    output = file
    completion = result
    let options = PHVideoRequestOptions()
    options.version = .original
    options.isNetworkAccessAllowed = false
    request = PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { av, _, _ in
      DispatchQueue.main.async {
        guard token == self.generation, self.completion != nil else { return }
        self.request = nil
        guard let source = av as? AVURLAsset,
              let bytes = try? source.url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              bytes > 0, bytes <= 500_000_000,
              let capacity = try? self.directory.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
              capacity > bytes + 64_000_000,
              source.tracks(withMediaType: .video).count == 1,
              let track = source.tracks(withMediaType: .video).first,
              !track.hasMediaCharacteristic(.containsHDRVideo),
              source.tracks(withMediaType: .audio).count <= 1 else { self.finish(token, nil); return }
        let hasAudio = !source.tracks(withMediaType: .audio).isEmpty
        let preset = height == 720 ? AVAssetExportPreset1280x720 : AVAssetExportPreset1920x1080
        guard let export = AVAssetExportSession(asset: source, presetName: preset),
              export.supportedFileTypes.contains(.mp4) else { self.finish(token,nil); return }
        self.session = export
        export.outputURL = file
        export.outputFileType = .mp4
        export.metadata = []
        export.shouldOptimizeForNetworkUse = true
        export.exportAsynchronously {
          DispatchQueue.main.async {
            guard token == self.generation, self.completion != nil else { try? FileManager.default.removeItem(at: file); return }
            let compressed = AVURLAsset(url: file)
            guard export.status == .completed,
                  let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size < bytes,
                  compressed.tracks(withMediaType: .video).count == 1,
                  (!compressed.tracks(withMediaType: .audio).isEmpty) == hasAudio,
                  abs(CMTimeGetSeconds(compressed.duration) - asset.duration) <= 1 else { self.finish(token,nil); return }
            self.finish(token, ["path":file.path,"originalBytes":bytes,"outputBytes":size])
          }
        }
      }
    }
  }

  private func finish(_ token: Int, _ value: [String:Any]?) {
    guard token == generation, let result = completion else { return }
    completion = nil
    session = nil
    request = nil
    if value == nil, let url = output { try? FileManager.default.removeItem(at: url) }
    output = nil
    result(value)
  }

  func cancel() {
    guard let result = completion else { return }
    generation += 1
    if let id = request { PHImageManager.default().cancelImageRequest(id) }
    session?.cancelExport()
    if let file = output { try? FileManager.default.removeItem(at: file) }
    request = nil; session = nil; output = nil; completion = nil
    result(nil)
  }

  func release(_ path: String) {
    let url = URL(fileURLWithPath: path).standardizedFileURL
    guard url.deletingLastPathComponent().path == directory.standardizedFileURL.path,
          url.pathExtension == "mp4" else { return }
    try? FileManager.default.removeItem(at: url)
  }

  func shareJpeg(_ data: Data, from controller: UIViewController, result: @escaping FlutterResult) {
    guard data.count >= 4, data.count <= 16 * 1024 * 1024,
          data.first == 0xff, data[data.startIndex + 1] == 0xd8 else { result(false); return }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("swipe-share", isDirectory: true)
    let file = directory.appendingPathComponent("SwipeClean-" + UUID().uuidString + ".jpg")
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try data.write(to:file, options:.atomic)
    } catch { result(false); return }
    var presenter = controller
    while let next = presenter.presentedViewController { presenter = next }
    let activity = UIActivityViewController(activityItems:[file], applicationActivities:nil)
    if let popover = activity.popoverPresentationController {
      popover.sourceView = presenter.view
      popover.sourceRect = CGRect(x:presenter.view.bounds.midX,y:presenter.view.bounds.midY,width:1,height:1)
      popover.permittedArrowDirections = []
    }
    activity.completionWithItemsHandler = { _,_,_,_ in try? FileManager.default.removeItem(at:file) }
    presenter.present(activity,animated:true)
    result(true)
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let mediaCopies = MediaCopyEngine()
  private let systemFeatures = SystemFeatures()

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    systemFeatures.consumeShareMarker()
  }

  override func application(_ application: UIApplication, open url: URL,
                            options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    if let route = SwipeSystem.route(url: url) {
      systemFeatures.enqueue(route)
      return true
    }
    return super.application(application, open: url, options: options)
  }

  override func application(_ application: UIApplication, performActionFor shortcutItem: UIApplicationShortcutItem,
                            completionHandler: @escaping (Bool) -> Void) {
    if SwipeSystem.routes.contains(shortcutItem.type) {
      systemFeatures.enqueue(shortcutItem.type)
      completionHandler(true)
    } else {
      super.application(application, performActionFor: shortcutItem, completionHandler: completionHandler)
    }
  }

  override func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
    if response.notification.request.identifier == "swipeclean.daily" || response.notification.request.identifier.hasPrefix("swipeclean.daily.") {
      systemFeatures.enqueue("today_review")
      completionHandler()
      return
    }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }

  private var cancelledThrough: Int64 = 0
  private var copies: [Int64: AnalysisCopy] = [:]
  private func cancelled(_ token: Int64?) -> Bool {
    guard let token = token else { return false }
    return token <= cancelledThrough
  }

  // 화면 유지 플래그는 백그라운드 진입 시에도 반드시 해제한다.
  override func applicationDidEnterBackground(_ application: UIApplication) {
    application.isIdleTimerDisabled = false
    mediaCopies.cancel()
    systemFeatures.analysisStatus(running: false)
    super.applicationDidEnterBackground(application)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    mediaCopies.clearStale()
    try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("swipe-share", isDirectory: true))
    UNUserNotificationCenter.current().delegate = self
    systemFeatures.installShortcuts()
    // 이전 강제 종료에서 남아 있는 활동 표시를 정리한다.
    systemFeatures.analysisStatus(running: false)
    if let shortcut = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
      systemFeatures.enqueue(shortcut.type)
    }
    if let url = launchOptions?[.url] as? URL, let route = SwipeSystem.route(url: url) {
      systemFeatures.enqueue(route)
    }
    // 이전 종료에서 남은 앱 전용 임시 분석 파일만 정리한다.
    let analysisDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("swipe-analysis", isDirectory: true)
    try? FileManager.default.removeItem(at: analysisDirectory)
    if let controller = window?.rootViewController as? FlutterViewController {
      systemFeatures.register(controller.binaryMessenger)
      FlutterMethodChannel(name: "swipe_clean/device", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { call, result in
          if call.method == "copyJpegSource" || call.method == "prepareVideoCopy" {
            guard let args = call.arguments as? [String:Any], let id = args["id"] as? String else { result(nil); return }
            if call.method == "copyJpegSource" { self.mediaCopies.jpegSource(id,result) }
            else { self.mediaCopies.video(id,height:args["height"] as? Int ?? 720,result:result) }
            return
          }
          if call.method == "cancelVideoCopy" { self.mediaCopies.cancel(); result(nil); return }
          if call.method == "releaseVideoCopy" {
            if let args = call.arguments as? [String:Any], let path = args["path"] as? String { self.mediaCopies.release(path) }
            result(nil); return
          }
          if call.method == "shareJpegCopy" {
            guard let args = call.arguments as? [String:Any], let bytes = (args["bytes"] as? FlutterStandardTypedData)?.data else { result(false); return }
            self.mediaCopies.shareJpeg(bytes,from:controller,result:result); return
          }
          if call.method == "specialMedia" {
            guard let args = call.arguments as? [String:Any], let ids = args["ids"] as? [String],
                  ids.count <= 100 else { result(nil); return }
            DispatchQueue.global(qos: .utility).async {
              let options = PHFetchOptions()
              options.includeAllBurstAssets = true
              let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options)
              var rows = [[String:Any]]()
              assets.enumerateObjects { asset, _, _ in
                guard asset.mediaType == .image else { return }
                var kinds = [String]()
                if asset.mediaSubtypes.contains(.photoLive) { kinds.append("live") }
                if PHAssetResource.assetResources(for: asset).contains(where: {
                  UTType($0.uniformTypeIdentifier)?.conforms(to: .rawImage) == true
                }) { kinds.append("raw") }
                if asset.burstIdentifier != nil { kinds.append("burst") }
                if !kinds.isEmpty {
                  var row: [String:Any] = ["id":asset.localIdentifier,"kinds":kinds]
                  if let burst = asset.burstIdentifier { row["burst"] = burst }
                  rows.append(row)
                }
              }
              let completed = rows
              DispatchQueue.main.async { result(completed) }
            }
            return
          }
          if call.method == "requestStoreReview" {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { result(false); return }
            SKStoreReviewController.requestReview(in: scene)
            result(true)
            return
          }
          if call.method == "shareSummary" {
            guard let args = call.arguments as? [String: Any], let text = args["text"] as? String,
                  !text.isEmpty, text.count <= 500 else { result(false); return }
            var presenter: UIViewController = controller
            while let next = presenter.presentedViewController { presenter = next }
            let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
              popover.sourceView = presenter.view
              popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
              popover.permittedArrowDirections = []
            }
            presenter.present(activity, animated: true)
            result(true)
            return
          }
          if call.method == "supportInfo" {
            result([
              "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
              "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
              "os": "iOS " + UIDevice.current.systemVersion
            ])
            return
          }
          if call.method == "openSupportMail" {
            guard let args = call.arguments as? [String: Any],
                  let subject = args["subject"] as? String, subject.count <= 200,
                  let body = args["body"] as? String, body.count <= 4000 else {
              result(false); return
            }
            // RFC 3986 unreserved 문자만 그대로 두어 메일 제목과 본문을 안전하게 인코딩한다.
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            guard let encodedSubject = subject.addingPercentEncoding(withAllowedCharacters: allowed),
                  let encodedBody = body.addingPercentEncoding(withAllowedCharacters: allowed),
                  let url = URL(string: "mailto:visionwill3322@gmail.com?subject=" + encodedSubject + "&body=" + encodedBody) else {
              result(false); return
            }
            UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
            return
          }
          if call.method == "setAnalysisAwake" {
            let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool ?? false
            UIApplication.shared.isIdleTimerDisabled = enabled && UIApplication.shared.applicationState != .background
            result(nil)
            return
          }
          if call.method == "cancelAnalysis" {
            if let args = call.arguments as? [String: Any], let token = (args["token"] as? NSNumber)?.int64Value {
              self.cancelledThrough = max(self.cancelledThrough, token)
              self.copies[token]?.cancel()
            }
            result(nil)
            return
          }
          if call.method == "analysisInfo" || call.method == "localThumbnail" || call.method == "localOriginal" {
            guard let args = call.arguments as? [String: Any], let id = args["id"] as? String,
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { result(nil); return }
            let token = (args["analysisToken"] as? NSNumber)?.int64Value
            guard !self.cancelled(token) else { result(nil); return }
            if call.method == "analysisInfo" {
              let screenshot = asset.mediaSubtypes.contains(.photoScreenshot)
              if asset.mediaType == .video {
                let options = PHVideoRequestOptions(); options.isNetworkAccessAllowed = false
                PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                  var info: [String: Any] = ["screenshot": screenshot]
                  if let url = (avAsset as? AVURLAsset)?.url, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { info["bytes"] = size }
                  DispatchQueue.main.async { result(self.cancelled(token) ? nil : info) }
                }
              } else {
                let options = PHContentEditingInputRequestOptions(); options.isNetworkAccessAllowed = false
                asset.requestContentEditingInput(with: options) { input, _ in
                  var info: [String: Any] = ["screenshot": screenshot]
                  if let url = input?.fullSizeImageURL, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { info["bytes"] = size }
                  DispatchQueue.main.async { result(self.cancelled(token) ? nil : info) }
                }
              }
              return
            }
            if call.method == "localThumbnail" {
              let options = PHImageRequestOptions()
              options.isNetworkAccessAllowed = false
              options.deliveryMode = .highQualityFormat
              options.resizeMode = .fast
              PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: min(1080, max(128, args["size"] as? Int ?? 256)), height: min(1080, max(128, args["size"] as? Int ?? 256))), contentMode: .aspectFit, options: options) { image, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                DispatchQueue.main.async { result(self.cancelled(token) ? nil : image?.jpegData(compressionQuality: 0.85).map { FlutterStandardTypedData(bytes: $0) }) }
              }
              return
            }
            // Live Photo, RAW+JPEG, 편집본처럼 복수 리소스인 사진을
            // 일부 파일만 읽고 완전 동일한 원본이라고 분류하지 않는다.
            guard !asset.mediaSubtypes.contains(.photoLive), let token = token else { result(nil); return }
            let resources = PHAssetResource.assetResources(for: asset)
            guard resources.count == 1, let resource = resources.first, resource.type == .photo else { result(nil); return }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("swipe-analysis", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(UUID().uuidString)
            guard FileManager.default.createFile(atPath: url.path, contents: nil),
                  let handle = try? FileHandle(forWritingTo: url) else {
              try? FileManager.default.removeItem(at: url)
              result(nil); return
            }
            let copy = AnalysisCopy(handle: handle)
            self.copies[token] = copy
            let options = PHAssetResourceRequestOptions(); options.isNetworkAccessAllowed = false
            let request = PHAssetResourceManager.default().requestData(
              for: resource, options: options,
              dataReceivedHandler: { data in copy.write(data) },
              completionHandler: { error in
                let success = copy.finish(error)
                DispatchQueue.main.async {
                  self.copies.removeValue(forKey: token)
                  let completed = success && !self.cancelled(token)
                  if !completed { try? FileManager.default.removeItem(at: url) }
                  result(completed ? url.path : nil)
                }
              })
            copy.setRequest(request)
            return
          }
          if call.method == "releaseOriginal" {
            if let args = call.arguments as? [String: Any], let path = args["path"] as? String {
              let root = FileManager.default.temporaryDirectory.appendingPathComponent("swipe-analysis").standardizedFileURL.path + "/"
              if URL(fileURLWithPath: path).standardizedFileURL.path.hasPrefix(root) { try? FileManager.default.removeItem(atPath: path) }
            }
            result(nil); return
          }
          if call.method == "size" {
            guard let args = call.arguments as? [String: Any], let id = args["id"] as? String,
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { result(nil); return }
            // 공개 API로 로컬 원본 크기를 스트리밍 집계하며 iCloud 다운로드는 금지한다.
            let resources = PHAssetResource.assetResources(for: asset)
            guard let resource = resources.first(where: { $0.type == .photo || $0.type == .video }) else { result(nil); return }
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = false
            var count: Int64 = 0
            PHAssetResourceManager.default().requestData(for: resource, options: options, dataReceivedHandler: { data in count += Int64(data.count) }, completionHandler: { error in
              DispatchQueue.main.async { result(error == nil ? NSNumber(value: count) : nil) }
            })
            return
          }
          guard call.method == "storage" else { result(FlutterMethodNotImplemented); return }
          do {
            let values = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
            result(["total": values[.systemSize] as? NSNumber ?? 0, "free": values[.systemFreeSize] as? NSNumber ?? 0])
          } catch { result(FlutterError(code: "storage", message: error.localizedDescription, details: nil)) }
        }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
