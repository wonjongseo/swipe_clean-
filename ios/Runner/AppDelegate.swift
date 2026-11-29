import Flutter
import UIKit
import Photos
import AVFoundation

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

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var cancelledThrough: Int64 = 0
  private var copies: [Int64: AnalysisCopy] = [:]
  private func cancelled(_ token: Int64?) -> Bool {
    guard let token = token else { return false }
    return token <= cancelledThrough
  }

  // 화면 유지 플래그는 백그라운드 진입 시에도 반드시 해제한다.
  override func applicationDidEnterBackground(_ application: UIApplication) {
    application.isIdleTimerDisabled = false
    super.applicationDidEnterBackground(application)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // 이전 종료에서 남은 앱 전용 임시 분석 파일만 정리한다.
    let analysisDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("swipe-analysis", isDirectory: true)
    try? FileManager.default.removeItem(at: analysisDirectory)
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(name: "swipe_clean/device", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { call, result in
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
