import Foundation
import AppIntents
import ActivityKit

@available(iOS 16.0, *)
struct TodayCleanupIntent: AppIntent {
    static var title: LocalizedStringResource = "Today's cleanup"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        SwipeSystem.queuedRoute = "today_review"
        NotificationCenter.default.post(name: SwipeSystem.routeNotification, object: "today_review")
        return .result()
    }
}

@available(iOS 16.0, *)
struct MemoryCleanupIntent: AppIntent {
    static var title: LocalizedStringResource = "On this day"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        SwipeSystem.queuedRoute = "memory_today"
        NotificationCenter.default.post(name: SwipeSystem.routeNotification, object: "memory_today")
        return .result()
    }
}

@available(iOS 16.0, *)
struct PhotoAnalysisIntent: AppIntent {
    static var title: LocalizedStringResource = "Photo analysis"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        SwipeSystem.queuedRoute = "analyze"
        NotificationCenter.default.post(name: SwipeSystem.routeNotification, object: "analyze")
        return .result()
    }
}

@available(iOS 16.1, *)
struct CleanupActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let processed: Int
        let total: Int
    }
    let title: String
}
