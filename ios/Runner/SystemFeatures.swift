import Flutter
import UIKit
import UserNotifications
import WidgetKit
import AppIntents
import ActivityKit
import Vision
import ImageIO

@available(iOS 16.0, *)
struct CleanupAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TodayCleanupIntent(), phrases: ["Start cleanup in \(.applicationName)"],
                    shortTitle: "Today's cleanup", systemImageName: "photo.stack")
        AppShortcut(intent: MemoryCleanupIntent(), phrases: ["Review memories in \(.applicationName)"],
                    shortTitle: "On this day", systemImageName: "calendar")
        AppShortcut(intent: PhotoAnalysisIntent(), phrases: ["Open photo analysis in \(.applicationName)"],
                    shortTitle: "Photo analysis", systemImageName: "sparkles")
    }
}

final class SystemFeatures {
    private var channel: FlutterMethodChannel?
    private var pending: String?
    private var observer: NSObjectProtocol?
    private var updating = false
    private var lastProgress = Date.distantPast
    private var activityID: String?
    private let ocrQueue = DispatchQueue(label: "swipeclean.ocr", qos: .userInitiated)

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: SwipeSystem.routeNotification, object: nil, queue: .main
        ) { [weak self] notice in
            if let route = notice.object as? String { self?.enqueue(route) }
        }
    }

    deinit {
        if let observer = observer { NotificationCenter.default.removeObserver(observer) }
    }

    func enqueue(_ route: String) {
        guard SwipeSystem.routes.contains(route) else { return }
        pending = route
        channel?.invokeMethod("routeAvailable", arguments: nil)
    }

    func consumeShareMarker() {
        guard let url = SwipeSystem.shareMarker,
              FileManager.default.fileExists(atPath: url.path) else { return }
        // 오래된 공유 요청이나 삭제에 실패한 마커는 다시 처리하지 않는다.
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        do { try FileManager.default.removeItem(at: url) } catch { return }
        if let date = modified, Date().timeIntervalSince(date) >= 0,
           Date().timeIntervalSince(date) < 300 { enqueue("share_review") }
    }

    func register(_ messenger: FlutterBinaryMessenger) {
        let bridge = FlutterMethodChannel(name: "swipe_clean/system", binaryMessenger: messenger)
        channel = bridge
        bridge.setMethodCallHandler { [weak self] call, result in
            guard let self = self else { result(nil); return }
            let args = call.arguments as? [String: Any] ?? [:]
            switch call.method {
            case "takeRoute":
                self.consumeShareMarker()
                let value = self.pending ?? SwipeSystem.queuedRoute
                self.pending = nil
                SwipeSystem.queuedRoute = nil
                result(value)
            case "snapshot":
                if let url = SwipeSystem.snapshotURL {
                    if args["available"] as? Bool == true,
                       let today = args["today"] as? Int, let goal = args["goal"] as? Int,
                       [10, 20, 50].contains(goal), today >= 0,
                       let day = args["day"] as? String, let updatedAt = (args["updatedAt"] as? NSNumber)?.int64Value,
                       let data = try? JSONEncoder().encode(CleanupSnapshot(today: today, goal: goal, day: day, updatedAt: updatedAt)) {
                        try? data.write(to: url, options: .atomic)
                    } else {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                if SwipeSystem.snapshotURL != nil { WidgetCenter.shared.reloadAllTimelines() }
                result(nil)
            case "reminder":
                self.reminder(args, result)
            case "recognizeText":
                self.recognize(args, result)
            case "analysisStatus":
                self.analysisStatus(running: args["running"] as? Bool == true,
                                    processed: args["processed"] as? Int ?? 0,
                                    total: args["total"] as? Int ?? 0)
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    func installShortcuts() {
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(type: "today_review", localizedTitle: SwipeSystem.localized("Today's cleanup", "오늘의 정리", "今日の整理"),
                localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: "photo.stack"), userInfo: nil),
            UIApplicationShortcutItem(type: "memory_today", localizedTitle: SwipeSystem.localized("On this day", "과거의 오늘", "思い出の今日"),
                localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: "calendar"), userInfo: nil),
            UIApplicationShortcutItem(type: "analyze", localizedTitle: SwipeSystem.localized("Photo analysis", "사진 분석", "写真分析"),
                localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: "sparkles"), userInfo: nil)
        ]
    }

    private func reminder(_ args: [String: Any], _ result: @escaping FlutterResult) {
        let center = UNUserNotificationCenter.current()
        let id = "swipeclean.daily"
        guard args["enabled"] as? Bool == true else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
            result(true); return
        }
        guard let hour = args["hour"] as? Int, let minute = args["minute"] as? Int,
              (0...23).contains(hour), (0...59).contains(minute) else { result(false); return }
        center.requestAuthorization(options: [.alert, .sound]) { approved, _ in
            guard approved else {
                center.removePendingNotificationRequests(withIdentifiers: [id])
                DispatchQueue.main.async { result(false) }; return
            }
            let content = UNMutableNotificationContent()
            content.title = "SwipeClean"
            content.body = SwipeSystem.localized("Take a moment to review your photos.", "잠깐 사진을 정리해 보세요.", "少しだけ写真を整理しませんか。")
            content.userInfo = ["swipeRoute": "today_review"]
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, minute: minute), repeats: true)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { error in
                DispatchQueue.main.async { result(error == nil) }
            }
        }
    }

    private func recognize(_ args: [String: Any], _ result: @escaping FlutterResult) {
        guard let data = (args["bytes"] as? FlutterStandardTypedData)?.data, data.count <= 4 * 1024 * 1024 else {
            result(nil); return
        }
        let language = args["language"] as? String ?? "en"
        ocrQueue.async {
            var output: String?
            defer { DispatchQueue.main.async { result(output) } }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1080,
                    kCGImageSourceCreateThumbnailWithTransform: true
                  ] as CFDictionary) else { return }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
            let preferred = language == "ko" ? "ko-KR" : language == "ja" ? "ja-JP" : "en-US"
            let languages = Array(Set([preferred, "en-US"]).intersection(supported))
            if !languages.isEmpty { request.recognitionLanguages = languages }
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
                output = String((request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n").prefix(16000))
            } catch {}
        }
    }

    func analysisStatus(running: Bool, processed: Int = 0, total: Int = 0) {
        guard #available(iOS 16.1, *) else { return }
        let active = running && UIApplication.shared.applicationState == .active && total > 0
        if !active {
            activityID = nil
            let activities = Activity<CleanupActivityAttributes>.activities
            Task {
                for activity in activities { await activity.end(using: nil, dismissalPolicy: .immediate) }
            }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled, !updating,
              Date().timeIntervalSince(lastProgress) >= 2 else { return }
        lastProgress = Date()
        let state = CleanupActivityAttributes.ContentState(processed: max(0, min(processed, total)), total: total)
        if let id = activityID, let activity = Activity<CleanupActivityAttributes>.activities.first(where: { $0.id == id }) {
            updating = true
            Task { @MainActor in
                await activity.update(using: state)
                updating = false
            }
        } else if activityID == nil {
            do {
                let activity = try Activity.request(attributes: CleanupActivityAttributes(title: "SwipeClean"),
                                                    contentState: state, pushType: nil)
                activityID = activity.id
            } catch {}
        }
    }
}
