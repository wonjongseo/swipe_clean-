import Flutter
import UIKit
import Photos
import StoreKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(name: "swipe_clean/device", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { call, result in
          if call.method == "entitlements" {
            if #available(iOS 15.0, *) {
              Task {
                var ids: [String] = []
                for await result in Transaction.currentEntitlements {
                  if case .verified(let transaction) = result, transaction.revocationDate == nil,
                     transaction.expirationDate == nil || transaction.expirationDate! > Date() {
                    ids.append(transaction.productID)
                  }
                }
                DispatchQueue.main.async { result(ids) }
              }
            } else { result([]) }
            return
          }
          if call.method == "analysisInfo" || call.method == "localThumbnail" || call.method == "localOriginal" {
            guard let args = call.arguments as? [String: Any], let id = args["id"] as? String,
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { result(nil); return }
            if call.method == "analysisInfo" {
              let screenshot = asset.mediaSubtypes.contains(.photoScreenshot)
              if asset.mediaType == .video {
                let options = PHVideoRequestOptions(); options.isNetworkAccessAllowed = false
                PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                  var info: [String: Any] = ["screenshot": screenshot]
                  if let url = (avAsset as? AVURLAsset)?.url, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { info["bytes"] = size }
                  DispatchQueue.main.async { result(info) }
                }
              } else {
                let options = PHContentEditingInputRequestOptions(); options.isNetworkAccessAllowed = false
                asset.requestContentEditingInput(with: options) { input, _ in
                  var info: [String: Any] = ["screenshot": screenshot]
                  if let url = input?.fullSizeImageURL, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize { info["bytes"] = size }
                  DispatchQueue.main.async { result(info) }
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
                DispatchQueue.main.async { result(image?.jpegData(compressionQuality: 0.85).map { FlutterStandardTypedData(bytes: $0) }) }
              }
              return
            }
            // Live Photo의 일부만 읽고 전체 파일 중복으로 단정하지 않는다.
            guard !asset.mediaSubtypes.contains(.photoLive) else { result(nil); return }
            let resources = PHAssetResource.assetResources(for: asset)
            guard let resource = resources.first(where: {$0.type == .fullSizePhoto}) ?? resources.first(where: {$0.type == .photo}) else { result(nil); return }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("swipe-analysis", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(UUID().uuidString)
            let options = PHAssetResourceRequestOptions(); options.isNetworkAccessAllowed = false
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
              if error != nil { try? FileManager.default.removeItem(at: url) }
              DispatchQueue.main.async { result(error == nil ? url.path : nil) }
            }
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
