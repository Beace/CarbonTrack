import Foundation
import SwiftUI
import WidgetKit
import Darwin

struct WidgetSleepStage: Codable, Sendable, Hashable {
    let kind: String
    let weight: Double
}

struct WidgetLatestActivity: Codable, Sendable, Hashable {
    let title: String
    let category: String
    let dateText: String
    let durationText: String
    let metricText: String
}

struct WidgetTelemetrySnapshot: Codable, Sendable {
    let schemaVersion: Int
    let language: String
    let isConnected: Bool
    let isDemoData: Bool
    let userName: String
    let watchModel: String
    let regionBadge: String
    let syncedAtText: String
    let syncedEpochSec: Int64

    let readinessScore: Int
    let readinessHasScore: Bool
    let readinessTierZh: String
    let readinessTierEn: String
    let readinessAdviceZh: String
    let readinessAdviceEn: String

    let bodyBattery: Int
    let bodyBatteryHigh: Int
    let bodyBatteryLow: Int
    let bodyBatteryCharge: Int
    let bodyBatteryDrain: Int
    let bodyBatterySeries: [Double]

    let restingHr: Int
    let currentHr: Int
    let peakHr: Int
    let minHr: Int
    let hrSeries: [Double]

    let steps: Int
    let stepsGoal: Int
    let distanceKm: Double
    let stepsWeekHit: Int
    let stepsWeekTotal: Int

    let sleepScore: Int
    let sleepDurationText: String
    let sleepBedtime: String
    let sleepWakeTime: String
    let deepText: String
    let lightText: String
    let remText: String
    let sleepStages: [WidgetSleepStage]

    let stressAvg: Int
    let stressMax: Int

    let hrvMs: Int
    let hrvBaseLow: Int
    let hrvBaseHigh: Int
    let hrvStatusZh: String
    let hrvStatusEn: String

    let acwr: Double
    let acuteLoad: Int
    let chronicLoad: Int

    let rhythm28Days: [Int]
    let sessions28d: Int
    let latestActivity: WidgetLatestActivity?

    var isEnglish: Bool {
        language.lowercased() == "en"
    }

    func tr(_ zh: String, _ en: String) -> String {
        isEnglish ? en : zh
    }

    var readinessTier: String {
        isEnglish ? readinessTierEn : readinessTierZh
    }

    var readinessAdvice: String {
        isEnglish ? readinessAdviceEn : readinessAdviceZh
    }

    var hrvStatus: String {
        isEnglish ? hrvStatusEn : hrvStatusZh
    }

    var stepsProgress: Double {
        guard stepsGoal > 0 else { return 0 }
        return min(max(Double(steps) / Double(stepsGoal), 0), 1.0)
    }

    var stepsPercent: Int {
        guard stepsGoal > 0 else { return 0 }
        return Int((Double(steps) / Double(stepsGoal) * 100.0).rounded())
    }

    var localizedSleepDuration: String {
        if isEnglish {
            return sleepDurationText
                .replacingOccurrences(of: "时", with: "h ")
                .replacingOccurrences(of: "分", with: "m")
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: .whitespaces)
        }
        return sleepDurationText
    }

    static let placeholder = WidgetTelemetrySnapshot(
        schemaVersion: 1,
        language: Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") == true ? "zh" : "en",
        isConnected: true,
        isDemoData: true,
        userName: "CarbonTrack",
        watchModel: "FR255",
        regionBadge: "CN",
        syncedAtText: "10:15",
        syncedEpochSec: Int64(Date().timeIntervalSince1970),
        readinessScore: 86,
        readinessHasScore: true,
        readinessTierZh: "巅峰就绪",
        readinessTierEn: "Prime",
        readinessAdviceZh: "自主神经与睡眠恢复极佳，适合高强度间歇或大重量训练。",
        readinessAdviceEn: "Autonomic & sleep recovery are prime for high-output training.",
        bodyBattery: 92,
        bodyBatteryHigh: 94,
        bodyBatteryLow: 31,
        bodyBatteryCharge: 63,
        bodyBatteryDrain: 2,
        bodyBatterySeries: [31, 38, 46, 53, 62, 74, 82, 86, 90, 94, 92],
        restingHr: 54,
        currentHr: 68,
        peakHr: 84,
        minHr: 51,
        hrSeries: [57, 55, 54, 52, 66, 53, 55, 54, 56, 70, 81, 68, 70],
        steps: 8221,
        stepsGoal: 7660,
        distanceKm: 6.4,
        stepsWeekHit: 5,
        stepsWeekTotal: 7,
        sleepScore: 82,
        sleepDurationText: "7h 32m",
        sleepBedtime: "00:19",
        sleepWakeTime: "08:10",
        deepText: "51m",
        lightText: "5h02m",
        remText: "1h39m",
        sleepStages: [
            WidgetSleepStage(kind: "light", weight: 1.2),
            WidgetSleepStage(kind: "deep", weight: 1.4),
            WidgetSleepStage(kind: "light", weight: 1.8),
            WidgetSleepStage(kind: "rem", weight: 1.1),
            WidgetSleepStage(kind: "light", weight: 1.6),
            WidgetSleepStage(kind: "rem", weight: 1.4),
            WidgetSleepStage(kind: "awake", weight: 0.3),
            WidgetSleepStage(kind: "light", weight: 1.0),
        ],
        stressAvg: 18,
        stressMax: 51,
        hrvMs: 45,
        hrvBaseLow: 37,
        hrvBaseHigh: 50,
        hrvStatusZh: "平衡",
        hrvStatusEn: "Balanced",
        acwr: 1.10,
        acuteLoad: 547,
        chronicLoad: 459,
        rhythm28Days: [
            2, 0, 3, 2, 0, 3, 1,
            3, 2, 3, 2, 3, 0, 4,
            3, 2, 3, 2, 2, 0, 4,
            3, 2, 4, 2, 3, 0, 3,
        ],
        sessions28d: 23,
        latestActivity: WidgetLatestActivity(
            title: "力量训练",
            category: "strength",
            dateText: "12-30",
            durationText: "1:03:18",
            metricText: "19.8 t"
        )
    )
}

enum WidgetSnapshotStore {
    private static let fileName = "widget_snapshot.json"

    private static func realUserHomeDirectory() -> URL? {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            let path = String(cString: dir)
            if !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return nil
    }

    private static func candidateSnapshotURLs() -> [URL] {
        var urls: [URL] = []

        // 1. Primary path inside CarbonTrack Desktop's Application Support (granted via temporary-exception entitlement)
        if let realHome = realUserHomeDirectory() {
            urls.append(
                realHome
                    .appendingPathComponent("Library", isDirectory: true)
                    .appendingPathComponent("Application Support", isDirectory: true)
                    .appendingPathComponent("com.beace.carbontrack.desktop", isDirectory: true)
                    .appendingPathComponent(fileName)
            )
        }

        // 2. Fallback inside the widget's own sandbox container Application Support
        if let containerSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            urls.append(containerSupport.appendingPathComponent(fileName))
        }

        return urls
    }

    static func loadLatest() -> WidgetTelemetrySnapshot {
        let fm = FileManager.default
        let decoder = JSONDecoder()

        var bestSnapshot: WidgetTelemetrySnapshot?
        var bestMtime: Date = .distantPast

        for url in candidateSnapshotURLs() {
            guard fm.isReadableFile(atPath: url.path) else { continue }
            guard let data = try? Data(contentsOf: url) else { continue }
            guard let decoded = try? decoder.decode(WidgetTelemetrySnapshot.self, from: data) else { continue }
            let mtime = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
            if bestSnapshot == nil || mtime >= bestMtime {
                bestSnapshot = decoded
                bestMtime = mtime
            }
        }

        return bestSnapshot ?? .placeholder
    }
}

struct CarbonWidgetPalette: Sendable {
    let isDark: Bool
    let isAccented: Bool

    var backgroundTop: Color {
        if isAccented { return .clear }
        return isDark ? Color(red: 0.082, green: 0.086, blue: 0.102) : Color(red: 0.968, green: 0.973, blue: 0.982)
    }

    var backgroundBottom: Color {
        if isAccented { return .clear }
        return isDark ? Color(red: 0.055, green: 0.058, blue: 0.071) : Color(red: 0.935, green: 0.945, blue: 0.962)
    }

    var tileFill: Color {
        if isAccented { return Color.primary.opacity(0.08) }
        return isDark ? Color.white.opacity(0.048) : Color.white.opacity(0.86)
    }

    var hairline: Color {
        if isAccented { return Color.primary.opacity(0.14) }
        return isDark ? Color.white.opacity(0.085) : Color.black.opacity(0.075)
    }

    var textPrimary: Color {
        if isAccented { return .primary }
        return isDark ? Color(red: 0.953, green: 0.957, blue: 0.965) : Color(red: 0.08, green: 0.09, blue: 0.11)
    }

    var textSecondary: Color {
        if isAccented { return .secondary }
        return isDark ? Color(red: 0.60, green: 0.62, blue: 0.67) : Color(red: 0.34, green: 0.38, blue: 0.44)
    }

    var textMuted: Color {
        if isAccented { return .secondary.opacity(0.8) }
        return isDark ? Color(red: 0.44, green: 0.47, blue: 0.53) : Color(red: 0.48, green: 0.52, blue: 0.58)
    }

    var emerald: Color {
        isDark ? Color(red: 0.239, green: 0.839, blue: 0.612) : Color(red: 0.055, green: 0.635, blue: 0.440)
    }

    var coral: Color {
        isDark ? Color(red: 1.0, green: 0.333, blue: 0.255) : Color(red: 0.902, green: 0.267, blue: 0.196)
    }

    var amber: Color {
        isDark ? Color(red: 0.961, green: 0.620, blue: 0.043) : Color(red: 0.851, green: 0.467, blue: 0.024)
    }

    var deepBlue: Color {
        isDark ? Color(red: 0.380, green: 0.490, blue: 0.950) : Color(red: 0.260, green: 0.370, blue: 0.850)
    }

    func readinessColor(score: Int, hasScore: Bool) -> Color {
        guard hasScore && score > 0 else { return textMuted }
        if score >= 75 { return emerald }
        if score >= 50 { return amber }
        return coral
    }
}

struct CarbonTrackEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetTelemetrySnapshot
}

struct CarbonTrackTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> CarbonTrackEntry {
        CarbonTrackEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (CarbonTrackEntry) -> Void) {
        let snap = context.isPreview ? WidgetSnapshotStore.loadLatest() : WidgetSnapshotStore.loadLatest()
        completion(CarbonTrackEntry(date: Date(), snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CarbonTrackEntry>) -> Void) {
        let now = Date()
        let snap = WidgetSnapshotStore.loadLatest()
        let entry = CarbonTrackEntry(date: now, snapshot: snap)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}
