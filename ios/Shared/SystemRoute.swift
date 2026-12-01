import Foundation

enum SwipeSystem {
    static let routes: Set<String> = [
        "today_review", "memory_today", "quick_cleanup", "analyze", "candidate_review", "share_review"
    ]
    // App Intent의 냉간 실행 시 AppDelegate 연결 이전의 요청도 한 번만 보존한다.
    static var queuedRoute: String?
    static let routeNotification = Notification.Name("SwipeClean.Route")
    static func route(url: URL) -> String? {
        guard url.scheme == "swipeclean", url.host == "open",
              url.query == nil, url.fragment == nil, url.user == nil,
              url.pathComponents.count == 2 else { return nil }
        let value = url.lastPathComponent
        return routes.contains(value) ? value : nil
    }
    static func url(_ route: String) -> URL {
        URL(string: "swipeclean://open/\(route)")!
    }
    static func localized(_ en: String, _ ko: String, _ ja: String) -> String {
        let lang = Locale.preferredLanguages.first ?? "en"
        if lang.hasPrefix("ko") { return ko }
        if lang.hasPrefix("ja") { return ja }
        return en
    }
    // 실제 App Group 설정이 없더라도 위젯의 바로가기 기능은 동작한다.
    static var container: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SwipeCleanAppGroup") as? String,
              group.hasPrefix("group.") else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }
    static var snapshotURL: URL? { container?.appendingPathComponent("cleanup-summary.json") }
    static var shareMarker: URL? { container?.appendingPathComponent("review-request") }
    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

struct CleanupSnapshot: Codable {
    let today: Int
    let goal: Int
    let day: String
    let updatedAt: Int64

    static func load() -> CleanupSnapshot? {
        guard let url = SwipeSystem.snapshotURL,
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              [10, 20, 50].contains(value.goal), value.today >= 0,
              value.day == SwipeSystem.day(Date()),
              Date().timeIntervalSince1970 * 1000 >= Double(value.updatedAt),
              Date().timeIntervalSince1970 * 1000 - Double(value.updatedAt) < 86_400_000 else { return nil }
        return value
    }
}
