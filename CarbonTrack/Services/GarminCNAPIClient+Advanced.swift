import CoreLocation
import Foundation
import os

// MARK: - Full Garmin Connect Read/Write Extensions (`connectapi.garmin.cn`)

extension GarminCNAPIClient {
    private static let advLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.beace.carbontrack", category: "GarminCNAdvanced")

    // MARK: - Authenticated JSON Mutation Helper (`POST / PUT / DELETE`)

    nonisolated static func sendJSONMutation(
        method: String,
        path: String,
        bodyObject: Any?,
        gateway: String,
        token: String
    ) async throws -> Data {
        guard let url = URL(string: gateway + path) else {
            throw GarminCNError.invalidResponse(0, "无效请求路径: \(path)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("connectapi.garmin.cn", forHTTPHeaderField: "DI-Backend")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("GCM-iOS-5.7.2", forHTTPHeaderField: "User-Agent")
        request.setValue("NT", forHTTPHeaderField: "NK")
        request.timeoutInterval = 20

        if let bodyObject {
            request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: bodyObject)
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw GarminCNError.sessionExpired
        }
        guard (200..<300).contains(status) else {
            let preview = String(data: data, encoding: .utf8) ?? ""
            throw GarminCNError.invalidResponse(status, String(preview.prefix(140)))
        }
        return data
    }

    // MARK: - 1. Hydration & Weight Write Endpoints

    static func logHydrationToGarmin(
        addML: Int,
        date: Date = Date(),
        session initialSession: GarminCNSession
    ) async throws {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"
        let dateStr = formatISODate(date)
        let localTS = formatLocalISOTimestamp(date)

        var payload: [String: Any] = [
            "calendarDate": dateStr,
            "timestampLocal": localTS,
            "valueInML": Double(addML),
        ]
        if let pk = session.userProfilePk {
            payload["userProfileId"] = pk
        }
        _ = try await sendJSONMutation(
            method: "PUT",
            path: "/usersummary-service/usersummary/hydration/log",
            bodyObject: payload,
            gateway: gateway,
            token: session.accessToken
        )
    }

    static func logWeightToGarmin(
        weightKg: Double,
        date: Date = Date(),
        session initialSession: GarminCNSession
    ) async throws {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"
        let localTS = formatLocalISOTimestamp(date)
        let gmtTS = formatGMTISOTimestamp(date)

        let payload: [String: Any] = [
            "dateTimestamp": localTS,
            "gmtTimestamp": gmtTS,
            "unitKey": "kg",
            "value": (weightKg * 100).rounded() / 100.0,
            "sourceType": "MANUAL",
        ]
        _ = try await sendJSONMutation(
            method: "POST",
            path: "/weight-service/user-weight",
            bodyObject: payload,
            gateway: gateway,
            token: session.accessToken
        )
    }

    // MARK: - 2. Gear Creation, Activity Gear Binding, Renaming & Strength Set Weight Editing

    static func createGearOnGarmin(
        brandName: String,
        modelName: String,
        displayName: String,
        maxDistanceKm: Double,
        firstUseDateISO: String,
        session initialSession: GarminCNSession
    ) async throws -> GarminGearItem {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"

        let cleanBrand = brandName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNick = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let customFull = "\(cleanBrand) \(cleanModel)".trimmingCharacters(in: .whitespacesAndNewlines)

        let payload: [String: Any] = [
            "gearTypeName": "Shoes",
            "gearStatusName": "active",
            "customMakeModel": customFull.isEmpty ? cleanNick : customFull,
            "displayName": cleanNick.isEmpty ? customFull : cleanNick,
            "dateBegin": "\(firstUseDateISO)T00:00:00.0",
            "maximumMeters": max(50_000.0, maxDistanceKm * 1000.0),
            "notified": false,
            "createDate": "\(firstUseDateISO)T00:00:00.0",
        ]

        let data: Data
        if let v2 = try? await sendJSONMutation(
            method: "POST",
            path: "/gear-service/gear/v2",
            bodyObject: payload,
            gateway: gateway,
            token: session.accessToken
        ) {
            data = v2
        } else {
            data = try await sendJSONMutation(
                method: "POST",
                path: "/gear-service/gear",
                bodyObject: payload,
                gateway: gateway,
                token: session.accessToken
            )
        }

        let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let uuid = GarminJSON.string(dict?["uuid"]) ?? UUID().uuidString.lowercased()
        return GarminGearItem(
            id: uuid,
            brandName: cleanBrand.isEmpty ? "跑鞋" : cleanBrand,
            modelName: cleanModel.isEmpty ? cleanNick : cleanModel,
            displayName: cleanNick.isEmpty ? customFull : cleanNick,
            gearType: "SHOES",
            totalDistanceKm: 0,
            maxDistanceKm: maxDistanceKm,
            totalActivities: 0,
            firstUseDateText: firstUseDateISO,
            isRetired: false
        )
    }

    static func linkGearToActivityOnGarmin(
        gearUUID: String,
        previousGearUUID: String?,
        activityID: String,
        session initialSession: GarminCNSession
    ) async throws {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"

        if let prev = previousGearUUID, !prev.isEmpty, prev != gearUUID {
            _ = try? await sendJSONMutation(
                method: "PUT",
                path: "/gear-service/gear/unlink/\(prev)/activity/\(activityID)",
                bodyObject: nil,
                gateway: gateway,
                token: session.accessToken
            )
        }
        _ = try await sendJSONMutation(
            method: "PUT",
            path: "/gear-service/gear/link/\(gearUUID)/activity/\(activityID)",
            bodyObject: nil,
            gateway: gateway,
            token: session.accessToken
        )
    }

    static func renameActivityOnGarmin(
        activityID: String,
        newName: String,
        session initialSession: GarminCNSession
    ) async throws {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"

        let numericID: Any = Int(activityID) ?? activityID
        let payload: [String: Any] = [
            "activityId": numericID,
            "activityName": newName,
        ]
        _ = try await sendJSONMutation(
            method: "PUT",
            path: "/activity-service/activity/\(activityID)",
            bodyObject: payload,
            gateway: gateway,
            token: session.accessToken
        )
    }

    static func updateStrengthSetOnGarmin(
        activityID: String,
        rawArrayIndex: Int,
        weightKg: Double,
        repsCount: Int,
        rawSetsData: Data?,
        session initialSession: GarminCNSession
    ) async throws -> Data? {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"

        var rootDict: [String: Any] = [:]
        if let rawSetsData,
           let decoded = (try? JSONSerialization.jsonObject(with: rawSetsData)) as? [String: Any]
        {
            rootDict = decoded
        }

        var rawSets = (rootDict["exerciseSets"] as? [[String: Any]]) ?? []
        guard rawArrayIndex >= 0, rawArrayIndex < rawSets.count else {
            return rawSetsData
        }
        rawSets[rawArrayIndex]["weight"] = max(0.0, (weightKg * 1000.0).rounded())
        rawSets[rawArrayIndex]["repetitionCount"] = max(1, repsCount)
        rootDict["activityId"] = Int(activityID) ?? activityID
        rootDict["exerciseSets"] = rawSets

        _ = try await sendJSONMutation(
            method: "PUT",
            path: "/activity-service/activity/\(activityID)/exerciseSets",
            bodyObject: rootDict,
            gateway: gateway,
            token: session.accessToken
        )
        return try? JSONSerialization.data(withJSONObject: rootDict)
    }

    static func updateDailyStepGoalOnGarmin(
        newGoal: Int,
        session initialSession: GarminCNSession
    ) async throws {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"
        let clampedGoal = max(1000, min(50000, newGoal))

        // 1. Primary Garmin Connect user-settings endpoint (`PUT /userprofile-service/userprofile/user-settings`)
        let userSettingsPayload: [String: Any] = [
            "userData": [
                "dailyStepGoal": clampedGoal,
                "autoStepGoalEnabled": false,
            ],
        ]
        if (try? await sendJSONMutation(
            method: "PUT",
            path: "/userprofile-service/userprofile/user-settings",
            bodyObject: userSettingsPayload,
            gateway: gateway,
            token: session.accessToken
        )) != nil {
            return
        }

        // 2. Fallback: personal-information dailyStepGoal endpoint
        let personalPayload: [String: Any] = ["dailyStepGoal": clampedGoal]
        if (try? await sendJSONMutation(
            method: "PUT",
            path: "/userprofile-service/userprofile/personal-information/dailyStepGoal/\(clampedGoal)",
            bodyObject: personalPayload,
            gateway: gateway,
            token: session.accessToken
        )) != nil {
            return
        }

        // 3. Secondary fallback: goal-service effective STEPS goal
        let todayISO = formatISODate(Date())
        let goalPayload: [String: Any] = [
            "goalValue": clampedGoal,
            "goalType": "STEPS",
        ]
        _ = try await sendJSONMutation(
            method: "PUT",
            path: "/goal-service/goal/user/effective/STEPS/\(todayISO)",
            bodyObject: goalPayload,
            gateway: gateway,
            token: session.accessToken
        )
    }

    static func updateWeightGoalOnGarmin(
        goalWeightKg: Double?,
        session initialSession: GarminCNSession
    ) async throws {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"

        // Garmin stores `goalWeight` in grams (e.g. 75.0 kg -> 75000.0)
        let gramsValue: Any = if let kg = goalWeightKg, kg > 20 {
            ((kg * 1000.0).rounded())
        } else {
            NSNull()
        }

        // 1. Primary endpoint: `/userprofile-service/userprofile/user-settings` (`userData.goalWeight` in grams)
        let userSettingsPayload: [String: Any] = [
            "userData": [
                "goalWeight": gramsValue,
            ],
        ]
        if (try? await sendJSONMutation(
            method: "PUT",
            path: "/userprofile-service/userprofile/user-settings",
            bodyObject: userSettingsPayload,
            gateway: gateway,
            token: session.accessToken
        )) != nil {
            return
        }

        guard let kg = goalWeightKg, kg > 20 else { return }

        // 2. Fallback endpoint: `/goal-service/goal/user/effective/WEIGHT_GRAMS/{date}`
        let todayISO = formatISODate(Date())
        let goalPayload: [String: Any] = [
            "goalValue": (kg * 1000.0).rounded(),
            "goalType": "WEIGHT_GRAMS",
        ]
        _ = try await sendJSONMutation(
            method: "PUT",
            path: "/goal-service/goal/user/effective/WEIGHT_GRAMS/\(todayISO)",
            bodyObject: goalPayload,
            gateway: gateway,
            token: session.accessToken
        )
    }

    // MARK: - 3. GPX / TCX Telemetry Export (Outdoor GPX + Indoor TCX Support & Offline XML Synthesizer)

    static func exportActivityGPXFile(
        activityID: String,
        title: String,
        routePoints: [ActivityRoutePoint],
        hrSeries: [Double] = [],
        session initialSession: GarminCNSession?
    ) async throws -> URL {
        let safeTitle = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: " ", with: "_")
        let hasGPS = !routePoints.isEmpty

        if let initialSession,
           let session = try? await GarminCNAuthService.ensureValidSession(initialSession)
        {
            let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"
            let candidateExports: [(ext: String, path: String)] = hasGPS
                ? [
                    ("gpx", "/download-service/export/gpx/activity/\(activityID)"),
                    ("tcx", "/download-service/export/tcx/activity/\(activityID)"),
                ]
                : [
                    ("tcx", "/download-service/export/tcx/activity/\(activityID)"),
                    ("csv", "/download-service/export/csv/activity/\(activityID)"),
                ]

            for candidate in candidateExports {
                guard let url = URL(string: gateway + candidate.path) else { continue }
                var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
                req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
                req.setValue("connectapi.garmin.cn", forHTTPHeaderField: "DI-Backend")
                req.setValue("GCM-iOS-5.7.2", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   data.count > 120
                {
                    let destURL = FileManager.default.temporaryDirectory
                        .appendingPathComponent("CarbonTrack_\(safeTitle)_\(activityID).\(candidate.ext)")
                    try data.write(to: destURL, options: .atomic)
                    return destURL
                }
            }
        }

        if hasGPS {
            let destURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("CarbonTrack_\(safeTitle)_\(activityID).gpx")
            var xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx creator="CarbonTrack for Garmin.cn" version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
              <trk>
                <name>\(title)</name>
                <trkseg>
            """
            for pt in routePoints {
                let eleTag = pt.altitudeMeters.map { String(format: "<ele>%.1f</ele>", $0) } ?? ""
                xml += String(format: "\n      <trkpt lat=\"%.6f\" lon=\"%.6f\">%@</trkpt>", pt.latitude, pt.longitude, eleTag)
            }
            xml += """

                </trkseg>
              </trk>
            </gpx>
            """
            try Data(xml.utf8).write(to: destURL, options: .atomic)
            return destURL
        } else {
            // Indoor non-GPS workout (e.g. StairMaster / Treadmill): synthesize Garmin TrainingCenterDatabase TCX with HR stream
            let destURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("CarbonTrack_\(safeTitle)_\(activityID).tcx")
            let isoFmt = ISO8601DateFormatter()
            let baseDate = Date()
            var tcx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
              <Activities>
                <Activity Sport="Other">
                  <Id>\(isoFmt.string(from: baseDate))</Id>
                  <Notes>\(title)</Notes>
                  <Lap StartTime="\(isoFmt.string(from: baseDate))">
                    <Track>
            """
            for (idx, bpm) in hrSeries.enumerated() {
                let ptTime = isoFmt.string(from: baseDate.addingTimeInterval(Double(idx * 15)))
                tcx += """

                      <Trackpoint>
                        <Time>\(ptTime)</Time>
                        <HeartRateBpm><Value>\(Int(bpm.rounded()))</Value></HeartRateBpm>
                      </Trackpoint>
                """
            }
            tcx += """

                    </Track>
                  </Lap>
                </Activity>
              </Activities>
            </TrainingCenterDatabase>
            """
            try Data(tcx.utf8).write(to: destURL, options: .atomic)
            return destURL
        }
    }

    // MARK: - 4. Monthly Training Calendar (`0-indexed` Garmin month!) & Structured Workouts

    static func fetchCalendarMonth(
        year: Int,
        month: Int,
        activities: [ActivitySummaryItem],
        workouts: [StructuredWorkoutItem],
        session initialSession: GarminCNSession?
    ) async -> CalendarMonthDataset {
        var remoteCalendarItems: [[String: Any]] = []

        // Fetch full month from `/calendar-service/year/{year}/month/{month - 1}` (Garmin 0-indexed month)
        if let initialSession,
           let session = try? await GarminCNAuthService.ensureValidSession(initialSession)
        {
            let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"
            let zeroIndexedMonth = max(0, min(11, month - 1))
            if let url = URL(string: gateway + "/calendar-service/year/\(year)/month/\(zeroIndexedMonth)") {
                var req = URLRequest(url: url)
                req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
                req.setValue("connectapi.garmin.cn", forHTTPHeaderField: "DI-Backend")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.setValue("GCM-iOS-5.7.2", forHTTPHeaderField: "User-Agent")
                req.timeoutInterval = 18

                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let calItems = dict["calendarItems"] as? [[String: Any]]
                {
                    remoteCalendarItems = calItems
                }
            }
        }

        return mergeCalendarMonth(
            year: year,
            month: month,
            activities: activities,
            calendarItems: remoteCalendarItems
        )
    }

    /// Merges synced `ActivitySummaryItem`s with Garmin `/calendar-service` `calendarItems`,
    /// deduplicating by Garmin activity ID (`activityId` / `id`) + same-day semantic fallback,
    /// converting Garmin calendar units (`distance` in cm, `duration` in ms), and computing
    /// monthly running distance (`月跑量`, runs only).
    static func mergeCalendarMonth(
        year: Int,
        month: Int,
        activities: [ActivitySummaryItem],
        calendarItems: [[String: Any]]
    ) -> CalendarMonthDataset {
        var itemsByDate: [String: [CalendarDayItem]] = [:]
        var seenActivityIDs: Set<String> = []
        let monthPrefix = String(format: "%04d-%02d-", year, month)

        // 1. Seed with synced local activities first (richest metadata: time, TE, strength sets, accurate distance)
        for act in activities where act.startDateISO.hasPrefix(monthPrefix) {
            let cleanID = act.id.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanID.isEmpty {
                if seenActivityIDs.contains(cleanID) { continue }
                seenActivityIDs.insert(cleanID)
            }
            let kind: String = switch act.category {
            case .run: "run"
            case .strength: "strength"
            case .other, .all:
                classifyCalendarSportKind(typeKeys: [act.sportTypeKey], title: act.title)
            }
            let entry = CalendarDayItem(
                id: "act-\(act.id)",
                dateISO: act.startDateISO,
                title: act.title,
                subtitle: act.subtitle,
                itemKind: kind,
                activityID: cleanID.isEmpty ? nil : cleanID,
                workoutID: nil,
                distanceKm: max(0, act.distanceMeters / 1000.0),
                durationSeconds: max(0, act.durationSeconds)
            )
            itemsByDate[act.startDateISO, default: []].append(entry)
        }

        // 2. Merge `/calendar-service` entries for full-month coverage & scheduled workouts
        for raw in calendarItems {
            guard let dateStr = GarminJSON.string(raw["date"]).map({ String($0.prefix(10)) }),
                  dateStr.hasPrefix(monthPrefix)
            else { continue }

            let itemType = (GarminJSON.string(raw["itemType"]) ?? "").lowercased()
            guard itemType == "activity" || itemType == "workout" else { continue }

            let rawID = GarminJSON.int(raw["id"]).map(String.init) ?? GarminJSON.string(raw["id"])
            // Note: Garmin `/calendar-service` stores the activity's ID in `id` (not `activityId`) for `itemType == "activity"`.
            let actID: String? = itemType == "activity"
                ? (GarminJSON.int(raw["activityId"]).map(String.init) ?? GarminJSON.string(raw["activityId"]) ?? rawID)
                : nil
            let wkID: String? = itemType == "workout"
                ? (GarminJSON.int(raw["workoutId"]).map(String.init) ?? GarminJSON.string(raw["workoutId"]) ?? rawID)
                : nil
            let stableID = rawID ?? actID ?? wkID ?? UUID().uuidString

            let rawTitle = GarminJSON.string(raw["title"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = rawTitle.isEmpty ? (itemType == "workout" ? "计划课表" : "佳明运动") : rawTitle

            // Garmin `/calendar-service` reports activity `distance` in centimeters (cm) and `duration` in milliseconds (ms).
            let distRaw = GarminJSON.double(raw["distance"]) ?? 0
            let distMeters = (itemType == "activity" && distRaw > 0) ? (distRaw / 100.0) : 0.0
            let distKm = distMeters / 1000.0

            let durRaw = GarminJSON.double(raw["duration"]) ?? GarminJSON.double(raw["elapsedDuration"]) ?? 0
            let durSec: Int = if itemType == "activity" {
                durRaw >= 1000 ? Int((durRaw / 1000.0).rounded()) : Int(max(0, durRaw).rounded())
            } else {
                durRaw > 86_400 ? Int((durRaw / 1000.0).rounded()) : Int(max(0, durRaw).rounded())
            }

            if itemType == "activity" {
                if let actID, !actID.isEmpty {
                    if seenActivityIDs.contains(actID) || itemsByDate[dateStr]?.contains(where: { $0.activityID == actID }) == true {
                        continue
                    }
                }
                // Semantic fallback dedup when an ID is missing or mismatched on the same date
                let normTitle = normalizeCalendarTitle(title)
                if let existingList = itemsByDate[dateStr],
                   existingList.contains(where: { existing in
                       guard existing.itemKind != "workout" else { return false }
                       let hasDistinctConfirmedIDs = existing.activityID != nil && actID != nil && existing.activityID != actID
                       if hasDistinctConfirmedIDs { return false }
                       guard normalizeCalendarTitle(existing.title) == normTitle else { return false }
                       if existing.durationSeconds == 0 || durSec == 0 { return true }
                       let tolerance = max(120, Int(Double(max(existing.durationSeconds, durSec)) * 0.08))
                       return abs(existing.durationSeconds - durSec) <= tolerance
                   })
                {
                    continue
                }
                if let actID, !actID.isEmpty {
                    seenActivityIDs.insert(actID)
                }
            } else {
                if itemsByDate[dateStr]?.contains(where: { existing in
                    guard existing.itemKind == "workout" else { return false }
                    if let wkID, !wkID.isEmpty, existing.workoutID == wkID { return true }
                    return existing.id == "cal-\(stableID)"
                }) == true {
                    continue
                }
            }

            var typeKeys: [String] = []
            for keyName in ["activityTypeKey", "sportTypeKey", "subType", "eventTypeKey", "activityType"] {
                if let s = GarminJSON.string(raw[keyName]) {
                    typeKeys.append(s)
                } else if let dict = raw[keyName] as? [String: Any], let s = GarminJSON.string(dict["typeKey"]) {
                    typeKeys.append(s)
                }
            }
            if let sportDict = raw["sportType"] as? [String: Any], let s = GarminJSON.string(sportDict["typeKey"]) {
                typeKeys.append(s)
            }

            let kind: String = itemType == "workout"
                ? "workout"
                : classifyCalendarSportKind(typeKeys: typeKeys, title: title)

            let clockPrefix: String? = {
                for tsKey in ["startTimestampLocal", "startTimeLocal"] {
                    if let ts = GarminJSON.string(raw[tsKey]), ts.count >= 16 {
                        let startIdx = ts.index(ts.startIndex, offsetBy: 11)
                        let endIdx = ts.index(ts.startIndex, offsetBy: 16)
                        let hhmm = String(ts[startIdx..<endIdx])
                        if hhmm.contains(":") { return hhmm }
                    }
                }
                return nil
            }()

            let sub: String = {
                if itemType == "workout" {
                    return "待执行课表 · 已排入手表日历"
                }
                var parts: [String] = []
                if let clockPrefix { parts.append(clockPrefix) }
                if distMeters >= 100 && kind != "strength" {
                    parts.append(String(format: "%.2f km", distKm))
                }
                if parts.isEmpty {
                    let kindLabel: String = switch kind {
                    case "run": "跑步记录"
                    case "strength": "力量训练"
                    default: "运动记录"
                    }
                    parts.append(kindLabel)
                }
                return parts.joined(separator: " · ")
            }()

            itemsByDate[dateStr, default: []].append(
                CalendarDayItem(
                    id: "cal-\(stableID)",
                    dateISO: dateStr,
                    title: title,
                    subtitle: sub,
                    itemKind: kind,
                    activityID: actID,
                    workoutID: wkID,
                    distanceKm: distKm,
                    durationSeconds: durSec
                )
            )
        }

        var totalRunKm = 0.0
        var workoutCount = 0
        var totalSec = 0
        var scheduled = 0
        for list in itemsByDate.values {
            for item in list {
                if item.itemKind == "workout" {
                    scheduled += 1
                } else {
                    workoutCount += 1
                    if item.itemKind == "run" {
                        totalRunKm += item.distanceKm
                    }
                    totalSec += item.durationSeconds
                }
            }
        }

        return CalendarMonthDataset(
            year: year,
            month: month,
            totalDistanceKm: totalRunKm,
            totalWorkouts: workoutCount,
            totalDurationText: GarminFormatter.compactHoursMinutes(seconds: totalSec),
            scheduledCount: scheduled,
            itemsByDate: itemsByDate
        )
    }

    private nonisolated static func normalizeCalendarTitle(_ title: String) -> String {
        title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
    }

    private nonisolated static func classifyCalendarSportKind(typeKeys: [String], title: String) -> String {
        let joinedKeys = typeKeys.joined(separator: " ").lowercased()
        let lowTitle = title.lowercased()
        if joinedKeys.contains("run") || joinedKeys.contains("treadmill") || joinedKeys.contains("track")
            || lowTitle.contains("跑步") || lowTitle.contains("跑") || lowTitle.contains("马拉松")
            || lowTitle.contains("running") || lowTitle.contains("treadmill")
        {
            return "run"
        }
        if joinedKeys.contains("strength") || joinedKeys.contains("weight")
            || lowTitle.contains("力量") || lowTitle.contains("举重") || lowTitle.contains("哑铃")
            || lowTitle.contains("杠铃") || lowTitle.contains("strength")
        {
            return "strength"
        }
        return "other"
    }

    static func uploadIntervalWorkoutToGarmin(
        draft: IntervalWorkoutDraft,
        session initialSession: GarminCNSession
    ) async throws -> StructuredWorkoutItem {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"

        let warmupSec = max(60, draft.warmupMinutes * 60)
        let cooldownSec = max(60, draft.cooldownMinutes * 60)
        let repCount = max(1, draft.repeatCount)
        let distM = max(100, draft.intervalDistanceMeters)
        let recSec = max(30, draft.recoverySeconds)

        let estSec = warmupSec + cooldownSec + repCount * (Int(Double(distM) / 1000.0 * draft.targetPaceMinPerKm * 60.0) + recSec)

        let sportType: [String: Any] = [
            "sportTypeId": 1,
            "sportTypeKey": "running",
            "displayOrder": 1,
        ]

        let warmupStep: [String: Any] = [
            "type": "ExecutableStepDTO",
            "stepOrder": 1,
            "stepType": ["stepTypeId": 1, "stepTypeKey": "warmup", "displayOrder": 1],
            "endCondition": ["conditionTypeId": 2, "conditionTypeKey": "time", "displayOrder": 2, "displayable": true],
            "endConditionValue": Double(warmupSec),
            "targetType": ["workoutTargetTypeId": 1, "workoutTargetTypeKey": "no.target", "displayOrder": 1],
        ]

        let runIntervalStep: [String: Any] = [
            "type": "ExecutableStepDTO",
            "stepOrder": 3,
            "stepType": ["stepTypeId": 3, "stepTypeKey": "interval", "displayOrder": 3],
            "endCondition": ["conditionTypeId": 3, "conditionTypeKey": "distance", "displayOrder": 3, "displayable": true],
            "endConditionValue": Double(distM),
            "targetType": ["workoutTargetTypeId": 6, "workoutTargetTypeKey": "pace.zone", "displayOrder": 6],
            "targetValueOne": draft.targetSpeedLowMPS,
            "targetValueTwo": draft.targetSpeedHighMPS,
        ]

        let recoveryStep: [String: Any] = [
            "type": "ExecutableStepDTO",
            "stepOrder": 4,
            "stepType": ["stepTypeId": 4, "stepTypeKey": "recovery", "displayOrder": 4],
            "endCondition": ["conditionTypeId": 2, "conditionTypeKey": "time", "displayOrder": 2, "displayable": true],
            "endConditionValue": Double(recSec),
            "targetType": ["workoutTargetTypeId": 1, "workoutTargetTypeKey": "no.target", "displayOrder": 1],
        ]

        let repeatGroup: [String: Any] = [
            "type": "RepeatGroupDTO",
            "stepOrder": 2,
            "stepType": ["stepTypeId": 6, "stepTypeKey": "repeat", "displayOrder": 6],
            "numberOfIterations": repCount,
            "endCondition": ["conditionTypeId": 7, "conditionTypeKey": "iterations", "displayOrder": 7, "displayable": false],
            "endConditionValue": Double(repCount),
            "smartRepeat": false,
            "workoutSteps": [runIntervalStep, recoveryStep],
        ]

        let cooldownStep: [String: Any] = [
            "type": "ExecutableStepDTO",
            "stepOrder": 5,
            "stepType": ["stepTypeId": 2, "stepTypeKey": "cooldown", "displayOrder": 2],
            "endCondition": ["conditionTypeId": 2, "conditionTypeKey": "time", "displayOrder": 2, "displayable": true],
            "endConditionValue": Double(cooldownSec),
            "targetType": ["workoutTargetTypeId": 1, "workoutTargetTypeKey": "no.target", "displayOrder": 1],
        ]

        let payload: [String: Any] = [
            "workoutName": draft.name,
            "sportType": sportType,
            "estimatedDurationInSecs": estSec,
            "workoutSegments": [
                [
                    "segmentOrder": 1,
                    "sportType": sportType,
                    "workoutSteps": [warmupStep, repeatGroup, cooldownStep],
                ],
            ],
        ]

        let data = try await sendJSONMutation(
            method: "POST",
            path: "/workout-service/workout",
            bodyObject: payload,
            gateway: gateway,
            token: session.accessToken
        )
        let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let wkID = GarminJSON.int(dict?["workoutId"]).map(String.init)
            ?? GarminJSON.string(dict?["workoutId"])
            ?? UUID().uuidString

        return StructuredWorkoutItem(
            id: wkID,
            name: draft.name,
            sportKey: "running",
            estimatedDurationText: "\(max(5, estSec / 60)) 分钟",
            stepsSummaryText: "热身 \(draft.warmupMinutes)分 · \(repCount)×(\(distM)m @ \(draft.formattedTargetPace) + 休 \(recSec)s) · 冷身 \(draft.cooldownMinutes)分",
            stepCount: 3
        )
    }

    static func scheduleWorkoutOnGarmin(
        workoutID: String,
        dateISO: String,
        session initialSession: GarminCNSession
    ) async throws {
        let session = try await GarminCNAuthService.ensureValidSession(initialSession)
        let gateway = session.usePersonalAPIGateway ? "https://personal.connectapi.garmin.cn" : "https://connectapi.garmin.cn"
        let payload: [String: Any] = ["date": dateISO]
        _ = try await sendJSONMutation(
            method: "POST",
            path: "/workout-service/schedule/\(workoutID)",
            bodyObject: payload,
            gateway: gateway,
            token: session.accessToken
        )
    }

    // MARK: - 5. Advanced Domain Parsers (SpO2, Respiration, Hydration, Sleep Coach, Gear, PRs, Badges, GPS & Weather)

    nonisolated static func parseSpO2AndRespiration(
        spo2Dict: [String: Any]?,
        respDict: [String: Any]?,
        fallbackWakingResp: Int
    ) -> SpO2RespirationTelemetry {
        var spo2Values: [Double] = []
        if let arr = spo2Dict?["spO2HourlyAverages"] as? [[Any]] {
            for row in arr where row.count >= 2 {
                if let v = GarminJSON.double(row[1]), v >= 75, v <= 100 {
                    spo2Values.append(v)
                }
            }
        } else if let arr = spo2Dict?["spO2SingleValues"] as? [[Any]] {
            for row in arr where row.count >= 2 {
                if let v = GarminJSON.double(row[1]), v >= 75, v <= 100 {
                    spo2Values.append(v)
                }
            }
        }

        let avgSpO2 = GarminJSON.int(spo2Dict?["averageSpO2"])
            ?? GarminJSON.int(spo2Dict?["avgSleepSpO2"])
            ?? (spo2Values.isEmpty ? 97 : Int((spo2Values.reduce(0, +) / Double(spo2Values.count)).rounded()))
        let lowSpO2 = GarminJSON.int(spo2Dict?["lowestSpO2"])
            ?? (spo2Values.min().map { Int($0.rounded()) } ?? max(90, avgSpO2 - 3))
        let sleepSpO2 = GarminJSON.int(spo2Dict?["avgSleepSpO2"]) ?? avgSpO2

        var respValues: [Double] = []
        var respLabels = ["00:00", "06:00", "12:00", "18:00", "24:00"]
        if let arr = respDict?["respirationValuesArray"] as? [[Any]], !arr.isEmpty {
            for row in arr where row.count >= 2 {
                if let v = GarminJSON.double(row[1]), v >= 6, v <= 45 {
                    respValues.append(v)
                }
            }
            respLabels = extractTupleTimeLabels(arr, valueIndex: 1, minValid: 6)
        }

        let wakingResp = GarminJSON.double(respDict?["avgWakingRespirationValue"]) ?? Double(fallbackWakingResp)
        let sleepResp = GarminJSON.double(respDict?["avgSleepRespirationValue"]) ?? max(11.0, wakingResp - 0.8)
        let loResp = GarminJSON.double(respDict?["lowestRespirationValue"]) ?? (respValues.min() ?? max(10.0, sleepResp - 2.0))
        let hiResp = GarminJSON.double(respDict?["highestRespirationValue"]) ?? (respValues.max() ?? (wakingResp + 4.0))

        return SpO2RespirationTelemetry(
            averageSpO2: max(80, min(100, avgSpO2)),
            lowestSpO2: max(75, min(100, lowSpO2)),
            sleepSpO2: max(80, min(100, sleepSpO2)),
            wakingRespiration: (wakingResp * 10).rounded() / 10.0,
            sleepRespiration: (sleepResp * 10).rounded() / 10.0,
            lowestRespiration: (loResp * 10).rounded() / 10.0,
            highestRespiration: (hiResp * 10).rounded() / 10.0,
            spo2Series: downsample(spo2Values.isEmpty ? [Double(sleepSpO2), Double(avgSpO2), Double(lowSpO2), Double(avgSpO2)] : spo2Values, targetCount: 28),
            respirationSeries: downsample(respValues.isEmpty ? [sleepResp, wakingResp, hiResp, wakingResp] : respValues, targetCount: 32),
            xAxisLabels: respLabels
        )
    }

    nonisolated static func parseHydration(_ dict: [String: Any]?) -> HydrationTelemetry {
        let intake = Int((GarminJSON.double(dict?["valueInML"]) ?? 0).rounded())
        let goal = Int((GarminJSON.double(dict?["goalInML"]) ?? 2500).rounded())
        let sweat = Int((GarminJSON.double(dict?["sweatLossInML"]) ?? 0).rounded())
        return HydrationTelemetry(
            intakeML: max(0, intake),
            goalML: max(1000, goal),
            sweatLossML: max(0, sweat)
        )
    }

    nonisolated static func parseSleepCoach(_ sleepDict: [String: Any]?, sleepSeconds: Int) -> SleepCoachTelemetry {
        let dto = GarminJSON.dict(sleepDict?["dailySleepDTO"]) ?? sleepDict ?? [:]
        let needObj = GarminJSON.dict(dto["sleepNeed"]) ?? GarminJSON.dict(sleepDict?["sleepNeed"])
        let baselineMin = GarminJSON.int(needObj?["baseline"]) ?? 460
        let actualNeedMin = GarminJSON.int(needObj?["actual"]) ?? baselineMin
        let feedbackRaw = (GarminJSON.string(needObj?["feedback"]) ?? "").uppercased()

        let adjustmentNote: String = if feedbackRaw.contains("INCREASED") || actualNeedMin > baselineMin + 10 {
            "近期训练负荷/恢复需求增加 · 建议多睡 \(actualNeedMin - baselineMin) 分钟"
        } else if feedbackRaw.contains("DECREASED") || actualNeedMin < baselineMin - 10 {
            "日间小睡/近期恢复充沛 · 今晚需求减少 \(baselineMin - actualNeedMin) 分钟"
        } else {
            "HRV 与急慢性负荷平衡 · 保持规律作息"
        }

        let napRows = (dto["dailyNapDTOS"] as? [[String: Any]])
            ?? (sleepDict?["dailyNapDTOS"] as? [[String: Any]])
            ?? []
        var naps: [SleepNapItem] = []
        for (idx, row) in napRows.enumerated() {
            let sec = GarminJSON.int(row["napTimeSec"]) ?? 0
            guard sec >= 180 else { continue }
            let start = formatLocalStringHHMM(GarminJSON.string(row["napStartTimestampLocal"])) ?? "午间"
            let end = formatLocalStringHHMM(GarminJSON.string(row["napEndTimestampLocal"])) ?? ""
            let rangeLabel = end.isEmpty ? start : "\(start)–\(end)"
            naps.append(
                SleepNapItem(
                    id: "nap-\(idx)",
                    startEndText: rangeLabel,
                    durationMinutes: max(1, sec / 60),
                    bodyBatteryGain: GarminJSON.int(row["bodyBatteryImpact"])
                )
            )
        }

        let sleptMin = sleepSeconds / 60
        let debt = sleptMin > 60 ? max(0, actualNeedMin - sleptMin) : 0
        return SleepCoachTelemetry(
            recommendedMinutes: max(360, min(600, actualNeedMin)),
            baselineMinutes: max(360, min(600, baselineMin)),
            adjustmentSummary: adjustmentNote,
            sleepDebtMinutes: debt,
            naps: naps
        )
    }

    nonisolated static func parseBodyBatteryFactors(
        bodyBatteryAny: Any?,
        sleepCharge: Int,
        activityDrain: Int,
        todayActivities: [ActivitySummaryItem],
        naps: [SleepNapItem]
    ) -> [BodyBatteryFactorEvent] {
        var events: [BodyBatteryFactorEvent] = []
        let bbDict = (bodyBatteryAny as? [[String: Any]])?.first ?? (bodyBatteryAny as? [String: Any]) ?? [:]

        if let rawList = bbDict["bodyBatteryActivityEventList"] as? [[String: Any]] {
            for (idx, ev) in rawList.enumerated() {
                let type = (GarminJSON.string(ev["eventType"]) ?? "EVENT").uppercased()
                let impact = GarminJSON.int(ev["bodyBatteryImpact"]) ?? 0
                guard impact != 0 else { continue }
                let timeLabel = formatLocalStringHHMM(GarminJSON.string(ev["eventStartTimeLocal"])) ?? "今日"
                let title: String = switch type {
                case "SLEEP": "夜间睡眠充能"
                case "NAP": "日间小睡恢复"
                case "ACTIVITY": GarminJSON.string(ev["activityName"]) ?? "运动训练消耗"
                case "RECOVERY": "静息放松回充"
                case "STRESS": "高压状态消耗"
                default: "生理波动"
                }
                events.append(
                    BodyBatteryFactorEvent(
                        id: "bbev-\(idx)",
                        timeText: timeLabel,
                        title: title,
                        deltaScore: impact,
                        category: type
                    )
                )
            }
        }

        if events.isEmpty {
            if sleepCharge > 0 {
                events.append(BodyBatteryFactorEvent(id: "syn-sleep", timeText: "睡眠", title: "夜间深度与 REM 充能", deltaScore: sleepCharge, category: "SLEEP"))
            }
            for nap in naps {
                events.append(BodyBatteryFactorEvent(id: "syn-\(nap.id)", timeText: nap.startEndText, title: "日间小睡补充", deltaScore: nap.bodyBatteryGain ?? max(3, nap.durationMinutes / 5), category: "NAP"))
            }
            for act in todayActivities.prefix(2) {
                let estDrain = -max(4, min(35, max(activityDrain, act.durationSeconds / 240)))
                events.append(BodyBatteryFactorEvent(id: "syn-act-\(act.id)", timeText: String(act.subtitle.prefix(5)), title: act.title, deltaScore: estDrain, category: "ACTIVITY"))
            }
            if events.count == 1, activityDrain > 0 {
                events.append(BodyBatteryFactorEvent(id: "syn-day", timeText: "日间", title: "日常活动与压力消耗", deltaScore: -abs(activityDrain), category: "STRESS"))
            }
        }
        return events
    }

    nonisolated static func parseGearList(_ gearAny: Any?) -> [GarminGearItem] {
        let arr = (gearAny as? [[String: Any]]) ?? []
        var items: [GarminGearItem] = []
        for (idx, raw) in arr.enumerated() {
            let uuid = GarminJSON.string(raw["uuid"]) ?? "gear-\(idx)"
            let brand = GarminJSON.string(raw["gearMakeName"]) ?? ""
            let model = GarminJSON.string(raw["gearModelName"]) ?? GarminJSON.string(raw["customMakeModel"]) ?? "运动装备"
            let nick = GarminJSON.string(raw["displayName"]) ?? model
            let typeName = (GarminJSON.string(raw["gearTypeName"]) ?? "SHOES").uppercased()
            let status = (GarminJSON.string(raw["gearStatusName"]) ?? "active").lowercased()
            let distMeters = GarminJSON.double(raw["totalDistance"]) ?? 0
            let maxMeters = GarminJSON.double(raw["maximumMeters"]) ?? 650_000
            let count = GarminJSON.int(raw["totalActivities"]) ?? 0
            let begin = GarminJSON.string(raw["dateBegin"]).map { String($0.prefix(10)) } ?? "--"

            items.append(
                GarminGearItem(
                    id: uuid,
                    brandName: brand.isEmpty ? "Garmin Gear" : brand,
                    modelName: model,
                    displayName: nick,
                    gearType: typeName,
                    totalDistanceKm: (distMeters / 100.0).rounded() / 10.0,
                    maxDistanceKm: maxMeters > 1000 ? (maxMeters / 1000.0).rounded() : 650,
                    totalActivities: count,
                    firstUseDateText: begin,
                    isRetired: status.contains("retire")
                )
            )
        }
        return items.sorted { !$0.isRetired && ($1.isRetired || $0.totalDistanceKm > $1.totalDistanceKm) }
    }

    nonisolated static func parsePersonalRecords(
        prsAny: Any?,
        activities: [ActivitySummaryItem],
        todaySteps: Int,
        recentStepGoalDays: [StepGoalDayItem] = [],
        todayISO: String = ""
    ) -> [PersonalRecordItem] {
        let rows: [[String: Any]] = {
            if let arr = prsAny as? [[String: Any]] { return arr }
            if let dict = prsAny as? [String: Any], let sub = dict["personalRecords"] as? [[String: Any]] { return sub }
            return []
        }()

        enum PRValueKind {
            case raceTime(distKm: Double)
            case distanceMeters
            case swimMeters
            case swimTime(distM: Double)
            case elevationMeters
            case watts
            case steps
            case days(note: String)
            case weightKg
        }

        struct PRMeta {
            let title: String
            let category: PersonalRecordCategory
            let kind: PRValueKind
            let symbol: String
            let defaultNote: String
        }

        let prMeta: [Int: PRMeta] = [
            // Running
            1: PRMeta(title: "最快 1 公里", category: .running, kind: .raceTime(distKm: 1.0), symbol: "bolt.fill", defaultNote: "跑步配速纪录"),
            2: PRMeta(title: "最快 1 英里", category: .running, kind: .raceTime(distKm: 1.60934), symbol: "bolt.circle.fill", defaultNote: "跑步配速纪录"),
            3: PRMeta(title: "最快 5K", category: .running, kind: .raceTime(distKm: 5.0), symbol: "medal.fill", defaultNote: "跑步竞速纪录"),
            4: PRMeta(title: "最快 10K", category: .running, kind: .raceTime(distKm: 10.0), symbol: "trophy.fill", defaultNote: "跑步耐力纪录"),
            5: PRMeta(title: "最快半程马拉松", category: .running, kind: .raceTime(distKm: 21.0975), symbol: "flag.checkered", defaultNote: "半马纪录"),
            6: PRMeta(title: "最快全程马拉松", category: .running, kind: .raceTime(distKm: 42.195), symbol: "crown.fill", defaultNote: "全马纪录"),
            7: PRMeta(title: "单次最远跑步", category: .running, kind: .distanceMeters, symbol: "road.lanes", defaultNote: "跑步耐力里程碑"),
            // Cycling
            8: PRMeta(title: "单次最远骑行", category: .cycling, kind: .distanceMeters, symbol: "bicycle", defaultNote: "骑行里程碑"),
            9: PRMeta(title: "最大单次爬升", category: .cycling, kind: .elevationMeters, symbol: "mountain.2.fill", defaultNote: "海拔爬升纪录"),
            10: PRMeta(title: "最快 40 公里骑行", category: .cycling, kind: .raceTime(distKm: 40.0), symbol: "bicycle.circle.fill", defaultNote: "40K 骑行计时"),
            11: PRMeta(title: "最大 20 分钟功率", category: .cycling, kind: .watts, symbol: "bolt.shield.fill", defaultNote: "FTP 功率峰值"),
            // Steps & Streaks (1:1 Parity with Garmin Connect Personal Records)
            12: PRMeta(title: "单日最高步数", category: .steps, kind: .steps, symbol: "shoeprints.fill", defaultNote: "单日步数巅峰"),
            13: PRMeta(title: "一周最大步数", category: .steps, kind: .steps, symbol: "calendar.badge.checkmark", defaultNote: "自然周累计巅峰"),
            14: PRMeta(title: "一个月最大步数", category: .steps, kind: .steps, symbol: "calendar", defaultNote: "自然月累计巅峰"),
            15: PRMeta(title: "最长连续达标天数", category: .steps, kind: .days(note: "历史最长连胜"), symbol: "flame.fill", defaultNote: "历史最长连胜"),
            16: PRMeta(title: "当前目标完成情况", category: .steps, kind: .days(note: "当前连续达标"), symbol: "checkmark.seal.fill", defaultNote: "当前连续达标"),
            // Pool Swimming
            17: PRMeta(title: "单次最远游泳", category: .swimming, kind: .swimMeters, symbol: "figure.pool.swim", defaultNote: "泳池耐力纪录"),
            18: PRMeta(title: "最快 100 米游泳", category: .swimming, kind: .swimTime(distM: 100), symbol: "drop.fill", defaultNote: "100m 冲刺"),
            19: PRMeta(title: "最快 400 米游泳", category: .swimming, kind: .swimTime(distM: 400), symbol: "drop.fill", defaultNote: "400m 自由泳"),
            20: PRMeta(title: "最快 750 米游泳", category: .swimming, kind: .swimTime(distM: 750), symbol: "drop.fill", defaultNote: "750m 计时"),
            21: PRMeta(title: "最快 1000 米游泳", category: .swimming, kind: .swimTime(distM: 1000), symbol: "drop.fill", defaultNote: "1000m 计时"),
            22: PRMeta(title: "最快 1500 米游泳", category: .swimming, kind: .swimTime(distM: 1500), symbol: "drop.fill", defaultNote: "1500m 计时"),
            // Strength
            23: PRMeta(title: "卧推最大重量", category: .strength, kind: .weightKg, symbol: "dumbbell.fill", defaultNote: "力量 1RM 纪录"),
            24: PRMeta(title: "深蹲最大重量", category: .strength, kind: .weightKg, symbol: "dumbbell.fill", defaultNote: "力量 1RM 纪录"),
            25: PRMeta(title: "硬拉最大重量", category: .strength, kind: .weightKg, symbol: "dumbbell.fill", defaultNote: "力量 1RM 纪录"),
        ]

        var out: [PersonalRecordItem] = []
        var seenTypes: Set<Int> = []
        for row in rows.sorted(by: { (GarminJSON.int($0["typeId"]) ?? 999) < (GarminJSON.int($1["typeId"]) ?? 999) }) {
            let typeID = GarminJSON.int(row["typeId"])
                ?? GarminJSON.int(GarminJSON.dict(row["personalRecordType"])?["typeId"])
            guard let typeID, !seenTypes.contains(typeID),
                  let val = GarminJSON.double(row["value"]),
                  val > 0
            else { continue }

            let meta: PRMeta
            if let mapped = prMeta[typeID] {
                meta = mapped
            } else {
                // Dynamic fallback for additional Garmin strength/custom PR typeIds
                let rawKey = (GarminJSON.string(row["prTypeLabelKey"])
                    ?? GarminJSON.string(GarminJSON.dict(row["personalRecordType"])?["typeKey"])
                    ?? GarminJSON.string(row["activityName"])
                    ?? "").lowercased()
                if rawKey.contains("step") && rawKey.contains("week") {
                    meta = prMeta[13]!
                } else if rawKey.contains("step") && rawKey.contains("month") {
                    meta = prMeta[14]!
                } else if rawKey.contains("streak") && rawKey.contains("current") {
                    meta = prMeta[16]!
                } else if rawKey.contains("streak") {
                    meta = prMeta[15]!
                } else if rawKey.contains("step") {
                    meta = prMeta[12]!
                } else if rawKey.contains("swim") {
                    meta = PRMeta(title: GarminJSON.string(row["activityName"]) ?? "游泳最佳纪录", category: .swimming, kind: .swimMeters, symbol: "figure.pool.swim", defaultNote: "游泳纪录")
                } else if rawKey.contains("strength") || rawKey.contains("bench") || rawKey.contains("squat") || rawKey.contains("deadlift") {
                    meta = PRMeta(title: GarminJSON.string(row["activityName"]) ?? "力量最大负重", category: .strength, kind: .weightKg, symbol: "dumbbell.fill", defaultNote: "力量纪录")
                } else {
                    continue
                }
            }
            seenTypes.insert(typeID)

            let actID = GarminJSON.int(row["activityId"]).map(String.init) ?? GarminJSON.string(row["activityId"])
            let dateStr = GarminJSON.string(row["actStartDateTimeInGMTFormatted"]).map { String($0.prefix(10)) }
                ?? GarminJSON.string(row["prStartTimeGmtFormatted"]).map { String($0.prefix(10)) }
                ?? GarminJSON.string(row["actStartDateTimeInGMT"]).map { String($0.prefix(10)) }
                ?? "历史最佳"

            let formatted: String
            let note: String
            switch meta.kind {
            case let .raceTime(distKm):
                let secs = Int(val.rounded())
                formatted = GarminFormatter.raceClock(seconds: secs)
                let mps = (distKm * 1000.0) / max(1.0, val)
                note = meta.category == .cycling
                    ? String(format: "%.1f km/h", mps * 3.6)
                    : GarminFormatter.pacePerKm(metersPerSecond: mps)
            case .distanceMeters:
                formatted = String(format: "%.2f km", val / 1000.0)
                note = GarminJSON.string(row["activityName"]) ?? meta.defaultNote
            case .swimMeters:
                formatted = "\(GarminFormatter.groupedInteger(Int(val.rounded()))) m"
                note = GarminJSON.string(row["activityName"]) ?? meta.defaultNote
            case let .swimTime(distM):
                let secs = Int(val.rounded())
                formatted = GarminFormatter.raceClock(seconds: secs)
                let pacePer100 = Int((val / max(1.0, distM / 100.0)).rounded())
                note = "\(GarminFormatter.mmss(seconds: pacePer100))/100m"
            case .elevationMeters:
                formatted = "\(GarminFormatter.groupedInteger(Int(val.rounded()))) m"
                note = meta.defaultNote
            case .watts:
                formatted = "\(Int(val.rounded())) W"
                note = meta.defaultNote
            case .steps:
                formatted = GarminFormatter.groupedInteger(Int(val.rounded()))
                note = meta.defaultNote
            case let .days(dayNote):
                formatted = "\(Int(val.rounded())) 天"
                note = dayNote
            case .weightKg:
                let kg = val > 500 ? val / 1000.0 : val
                formatted = String(format: "%.1f kg", kg)
                note = GarminJSON.string(row["activityName"]) ?? meta.defaultNote
            }

            out.append(
                PersonalRecordItem(
                    id: "pr-\(typeID)",
                    categoryTitle: meta.title,
                    formattedValue: formatted,
                    paceOrNoteText: note,
                    achievedDateText: dateStr,
                    activityID: actID,
                    sfSymbol: meta.symbol,
                    category: meta.category
                )
            )
        }

        // Supplement current step goal streak when Garmin PR response omits typeId 16
        if !seenTypes.contains(16), !recentStepGoalDays.isEmpty {
            var streak = 0
            let completedDays = recentStepGoalDays.reversed()
            for day in completedDays {
                if day.isGoalMet {
                    streak += 1
                } else if day.isToday {
                    // Today is still in progress; check streak through yesterday
                    continue
                } else {
                    break
                }
            }
            if streak > 0 {
                let dateLabel = todayISO.isEmpty ? "今日" : todayISO
                out.append(
                    PersonalRecordItem(
                        id: "pr-16-derived",
                        categoryTitle: "当前目标完成情况",
                        formattedValue: "\(streak) 天",
                        paceOrNoteText: "当前连续达标",
                        achievedDateText: dateLabel,
                        activityID: nil,
                        sfSymbol: "checkmark.seal.fill",
                        category: .steps
                    )
                )
            }
        }

        // Supplement with longest synced run & highest steps if Garmin PR list was completely empty
        if out.isEmpty {
            let runs = activities.filter { $0.category == .run && $0.distanceMeters > 500 }
            if let longest = runs.max(by: { $0.distanceMeters < $1.distanceMeters }) {
                out.append(
                    PersonalRecordItem(
                        id: "pr-recent-long",
                        categoryTitle: "近期最远跑步",
                        formattedValue: GarminFormatter.distanceKm(longest.distanceMeters),
                        paceOrNoteText: longest.title,
                        achievedDateText: longest.startDateISO.isEmpty ? "近期" : longest.startDateISO,
                        activityID: longest.id,
                        sfSymbol: "road.lanes",
                        category: .running
                    )
                )
            }
            if todaySteps > 0 {
                out.append(
                    PersonalRecordItem(
                        id: "pr-today-steps",
                        categoryTitle: "单日最高步数",
                        formattedValue: GarminFormatter.groupedInteger(todaySteps),
                        paceOrNoteText: "持续刷新中",
                        achievedDateText: todayISO.isEmpty ? "今日" : todayISO,
                        activityID: nil,
                        sfSymbol: "shoeprints.fill",
                        category: .steps
                    )
                )
            }
        }
        return out
    }

    nonisolated static func parseEarnedBadges(_ badgesAny: Any?) -> [EarnedBadgeItem] {
        let arr = (badgesAny as? [[String: Any]]) ?? []
        var items: [EarnedBadgeItem] = []
        for (idx, raw) in arr.prefix(24).enumerated() {
            guard let name = GarminJSON.string(raw["badgeName"]) else { continue }
            let pts = GarminJSON.int(raw["badgePoints"]) ?? 1
            let count = max(1, GarminJSON.int(raw["badgeEarnedNumber"]) ?? 1)
            let earnedDate = GarminJSON.string(raw["badgeEarnedDate"]).map { String($0.prefix(10)) } ?? "已解锁"
            let key = (GarminJSON.string(raw["badgeKey"]) ?? "").lowercased()
            let symbol: String = if key.contains("run") || key.contains("5k") || key.contains("marathon") {
                "figure.run.circle.fill"
            } else if key.contains("step") || key.contains("walk") {
                "shoeprints.fill"
            } else if key.contains("sleep") {
                "moon.stars.fill"
            } else if key.contains("strength") {
                "dumbbell.fill"
            } else {
                "medal.star.fill"
            }
            items.append(
                EarnedBadgeItem(
                    id: GarminJSON.int(raw["badgeId"]).map(String.init) ?? "badge-\(idx)",
                    name: name,
                    points: pts,
                    earnedDateText: earnedDate,
                    earnedCount: count,
                    sfSymbol: symbol
                )
            )
        }
        return items
    }

    nonisolated static func parseStructuredWorkouts(_ workoutsAny: Any?) -> [StructuredWorkoutItem] {
        let arr = (workoutsAny as? [[String: Any]]) ?? []
        var out: [StructuredWorkoutItem] = []
        var seenSignatures: Set<String> = []

        for (idx, raw) in arr.prefix(40).enumerated() {
            let id = GarminJSON.int(raw["workoutId"]).map(String.init)
                ?? GarminJSON.string(raw["workoutId"])
                ?? "wk-\(idx)"
            let name = (GarminJSON.string(raw["workoutName"]) ?? "结构化训练课表")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let sport = (GarminJSON.string(GarminJSON.dict(raw["sportType"])?["sportTypeKey"]) ?? "running").lowercased()
            let estSec = GarminJSON.int(raw["estimatedDurationInSecs"]) ?? 0
            let estMins = estSec > 0 ? max(5, estSec / 60) : 0
            let durationText = estMins > 0 ? "\(estMins) 分钟" : "自定配速"

            // Deduplicate identical workout name + duration generated repeatedly by Garmin Coach / Daily Suggested Workouts
            let sig = "\(name.lowercased())|\(durationText)|\(sport)"
            guard !seenSignatures.contains(sig) else { continue }
            seenSignatures.insert(sig)

            let segs = (raw["workoutSegments"] as? [[String: Any]]) ?? []
            var stepCount = 0
            for seg in segs {
                stepCount += ((seg["workoutSteps"] as? [[String: Any]])?.count ?? 0)
            }

            let descText = GarminJSON.string(raw["description"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = name.lowercased()
            let summary: String
            if !descText.isEmpty && descText.count <= 36 {
                summary = descText
            } else if sport.contains("strength") || lower.contains("力量") || lower.contains("核心") {
                summary = stepCount > 1 ? "力量抗阻 · \(stepCount) 组动作编排" : "全身抗阻与核心稳定"
            } else if lower.contains("间歇") || lower.contains("冲刺") || lower.contains("800") || lower.contains("400") || lower.contains("interval") || lower.contains("vo2") {
                summary = stepCount > 1 ? "高强度间歇 · \(stepCount) 阶段冲刺" : "无氧速度与摄氧量刺激"
            } else if lower.contains("节奏") || lower.contains("阈值") || lower.contains("tempo") || lower.contains("threshold") {
                summary = "乳酸阈值巡航 · Z3–Z4 稳态"
            } else if lower.contains("恢复") || lower.contains("区间 1") || lower.contains("区间1") || lower.contains("recovery") || lower.contains("轻松") {
                summary = "低心率主动恢复 · Z1–Z2"
            } else if lower.contains("基准") || lower.contains("base") || lower.contains("有氧") {
                summary = "有氧耐力打底 · Z2 轻松巡航"
            } else if sport.contains("cycl") {
                summary = stepCount > 1 ? "骑行功率课表 · \(stepCount) 阶段" : "有氧骑行踏频巡航"
            } else {
                summary = stepCount > 1 ? "多阶段结构化训练 · \(stepCount) 阶段" : "佳明结构化训练课表"
            }

            out.append(
                StructuredWorkoutItem(
                    id: id,
                    name: name,
                    sportKey: sport,
                    estimatedDurationText: durationText,
                    stepsSummaryText: summary,
                    stepCount: max(1, stepCount)
                )
            )
            if out.count >= 24 { break }
        }
        return out
    }

    nonisolated static func parseHRVDailyBaselineTrend(
        hrvDailyAny: Any?,
        todayHRV: NightHRVTelemetry,
        todayRHR: Int,
        referenceDate: Date
    ) -> [DailyHRVBaselinePoint] {
        let summaries: [[String: Any]] = {
            if let dict = hrvDailyAny as? [String: Any], let arr = dict["hrvSummaries"] as? [[String: Any]] {
                return arr
            }
            if let arr = hrvDailyAny as? [[String: Any]] {
                return arr
            }
            return []
        }()

        var pts: [DailyHRVBaselinePoint] = []
        for row in summaries {
            guard let cDate = GarminJSON.string(row["calendarDate"]).map({ String($0.prefix(10)) }),
                  let val = GarminJSON.double(row["lastNightAvg"]) ?? GarminJSON.double(row["weeklyAvg"]),
                  val > 5
            else { continue }
            let baseline = GarminJSON.dict(row["baseline"])
            let lo = GarminJSON.double(baseline?["balancedLow"])
            let hi = GarminJSON.double(baseline?["balancedUpper"])
            let status = GarminFormatter.hrvStatusChinese(GarminJSON.string(row["status"]))
            let parts = cDate.split(separator: "-")
            let label = parts.count == 3 ? "\(parts[1])/\(parts[2])" : cDate
            pts.append(
                DailyHRVBaselinePoint(
                    id: cDate,
                    dateLabel: label,
                    hrvMs: val,
                    restingHR: nil,
                    baselineLow: lo,
                    baselineHigh: hi,
                    statusText: status
                )
            )
        }

        let todayISO = formatISODate(referenceDate)
        if !pts.contains(where: { $0.id == todayISO }), todayHRV.lastNightAvgMs > 5 {
            let parts = todayISO.split(separator: "-")
            let label = parts.count == 3 ? "\(parts[1])/\(parts[2])" : todayISO
            pts.append(
                DailyHRVBaselinePoint(
                    id: todayISO,
                    dateLabel: label,
                    hrvMs: Double(todayHRV.lastNightAvgMs),
                    restingHR: todayRHR > 25 ? Double(todayRHR) : nil,
                    baselineLow: todayHRV.baselineLowMs.map(Double.init),
                    baselineHigh: todayHRV.baselineHighMs.map(Double.init),
                    statusText: todayHRV.statusLabel
                )
            )
        }
        return pts.sorted { $0.id < $1.id }
    }

    nonisolated static func buildWeeklyVolumeBuckets(
        activities: [ActivitySummaryItem],
        todayIntensityMinutes: Int,
        referenceDate: Date
    ) -> [WeeklyVolumeBucket] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday

        let currentWeekStart = cal.dateInterval(of: .weekOfYear, for: referenceDate)?.start ?? referenceDate
        var buckets: [WeeklyVolumeBucket] = []

        let isoFmt = DateFormatter()
        isoFmt.calendar = cal
        isoFmt.locale = Locale(identifier: "en_US_POSIX")
        isoFmt.dateFormat = "yyyy-MM-dd"

        let mdFmt = DateFormatter()
        mdFmt.calendar = cal
        mdFmt.locale = Locale(identifier: "en_US_POSIX")
        mdFmt.dateFormat = "MM/dd"

        for weekOffset in stride(from: 5, through: 0, by: -1) {
            guard let wStart = cal.date(byAdding: .weekOfYear, value: -weekOffset, to: currentWeekStart),
                  let wEnd = cal.date(byAdding: .day, value: 7, to: wStart)
            else { continue }

            var runMeters = 0.0
            var durSec = 0
            var count = 0
            for act in activities {
                guard let actDate = isoFmt.date(from: act.startDateISO) else { continue }
                if actDate >= wStart && actDate < wEnd {
                    count += 1
                    durSec += act.durationSeconds
                    if act.category == .run {
                        runMeters += act.distanceMeters
                    }
                }
            }
            let durMin = durSec / 60
            let estIntensity = weekOffset == 0 ? max(todayIntensityMinutes, Int(Double(durMin) * 1.35)) : Int(Double(durMin) * 1.35)
            buckets.append(
                WeeklyVolumeBucket(
                    id: isoFmt.string(from: wStart),
                    weekLabel: weekOffset == 0 ? "本周" : mdFmt.string(from: wStart),
                    runDistanceKm: (runMeters / 100.0).rounded() / 10.0,
                    totalDurationMinutes: durMin,
                    workoutCount: count,
                    intensityMinutes: estIntensity
                )
            )
        }
        return buckets
    }

    // MARK: - 6. Outdoor GPS Polyline, 1km Markers, Multi-Channel Streams & Weather Parser

    nonisolated static func parseActivityWeather(_ weatherDict: [String: Any]?) -> ActivityWeatherInfo? {
        guard let weatherDict,
              let rawTempF = GarminJSON.double(weatherDict["temp"])
        else { return nil }

        let tempC = Int(((rawTempF - 32.0) * 5.0 / 9.0).rounded())
        let appF = GarminJSON.double(weatherDict["apparentTemp"]) ?? rawTempF
        let appC = Int(((appF - 32.0) * 5.0 / 9.0).rounded())
        let hum = GarminJSON.int(weatherDict["relativeHumidity"]) ?? 50
        let windMph = GarminJSON.double(weatherDict["windSpeed"]) ?? 0
        let windKmh = Int((windMph * 1.60934).rounded())

        let typeDTO = GarminJSON.dict(weatherDict["weatherTypeDTO"])
        let desc = (GarminJSON.string(typeDTO?["desc"]) ?? GarminJSON.string(weatherDict["weatherTypeDesc"]) ?? "").lowercased()
        let (zhCond, symbol): (String, String) = if desc.contains("rain") || desc.contains("shower") || desc.contains("drizzle") {
            ("降雨", "cloud.rain.fill")
        } else if desc.contains("snow") {
            ("降雪", "cloud.snow.fill")
        } else if desc.contains("cloud") || desc.contains("overcast") {
            ("多云", "cloud.sun.fill")
        } else if desc.contains("fog") || desc.contains("mist") || desc.contains("haze") {
            ("轻雾", "cloud.fog.fill")
        } else {
            ("晴好", "sun.max.fill")
        }

        return ActivityWeatherInfo(
            temperatureCelsius: tempC,
            apparentCelsius: appC,
            humidityPct: hum,
            windSpeedKmh: windKmh,
            conditionText: zhCond,
            sfSymbol: symbol
        )
    }

    nonisolated static func parseFullActivityStreamsAndRoute(
        chartDict: [String: Any]?,
        activityDict: [String: Any]?
    ) -> (
        hr: [Double],
        power: [Double],
        speedKmh: [Double],
        elevation: [Double],
        cadence: [Double],
        gct: [Double],
        hasPower: Bool,
        sampleCount: Int,
        route: [ActivityRoutePoint],
        kmMarkers: [ActivityKilometerMarker]
    ) {
        var hrVals: [Double] = []
        var pwrVals: [Double] = []
        var spdVals: [Double] = []
        var eleVals: [Double] = []
        var cadVals: [Double] = []
        var gctVals: [Double] = []
        var rawRoute: [ActivityRoutePoint] = []

        let descriptors = (chartDict?["metricDescriptors"] as? [[String: Any]]) ?? []
        let rows = (chartDict?["activityDetailMetrics"] as? [[String: Any]]) ?? []

        var hrIdx: Int?
        var powerIdx: Int?
        var speedIdx: Int?
        var eleIdx: Int?
        var cadIdx: Int?
        var doubleCadIdx: Int?
        var gctIdx: Int?
        var latIdx: Int?
        var lonIdx: Int?

        for desc in descriptors {
            let key = (GarminJSON.string(desc["key"]) ?? "").lowercased()
            let idx = GarminJSON.int(desc["metricsIndex"])
            switch key {
            case "directheartrate": hrIdx = idx
            case "directpower": powerIdx = idx
            case "directspeed": speedIdx = idx
            case "directelevation", "directcorrectedaltitude": eleIdx = idx
            case "directdoublecadence": doubleCadIdx = idx
            case "directruncadence", "directbikecadence": cadIdx = idx
            case "directgroundcontacttime": gctIdx = idx
            case "directlatitude": latIdx = idx
            case "directlongitude": lonIdx = idx
            default: break
            }
        }

        for (rIdx, row) in rows.enumerated() {
            guard let metrics = row["metrics"] as? [Any] else { continue }
            let hr = hrIdx.flatMap { $0 < metrics.count ? GarminJSON.double(metrics[$0]) : nil }
            let pwr = powerIdx.flatMap { $0 < metrics.count ? GarminJSON.double(metrics[$0]) : nil }
            let spd = speedIdx.flatMap { $0 < metrics.count ? GarminJSON.double(metrics[$0]) : nil }
            let ele = eleIdx.flatMap { $0 < metrics.count ? GarminJSON.double(metrics[$0]) : nil }
            let cad = doubleCadIdx.flatMap { $0 < metrics.count ? GarminJSON.double(metrics[$0]) : nil }
                ?? cadIdx.flatMap { $0 < metrics.count ? GarminJSON.double(metrics[$0]).map { $0 < 115 ? $0 * 2.0 : $0 } : nil }
            let gct = gctIdx.flatMap { $0 < metrics.count ? GarminJSON.double(metrics[$0]) : nil }

            if let hr, hr > 30 { hrVals.append(hr) }
            if let pwr, pwr > 0 { pwrVals.append(pwr) }
            if let spd, spd > 0.1 { spdVals.append(spd * 3.6) }
            if let ele, ele > -400, ele < 9000 { eleVals.append(ele) }
            if let cad, cad > 40 { cadVals.append(cad) }
            if let gct, gct > 80, gct < 600 { gctVals.append(gct) }

            if let latIdx, let lonIdx,
               latIdx < metrics.count, lonIdx < metrics.count,
               let lat = GarminJSON.double(metrics[latIdx]),
               let lon = GarminJSON.double(metrics[lonIdx]),
               abs(lat) > 0.01, abs(lat) <= 90,
               abs(lon) > 0.01, abs(lon) <= 180
            {
                rawRoute.append(
                    ActivityRoutePoint(
                        id: rIdx,
                        latitude: lat,
                        longitude: lon,
                        speedMetersPerSecond: spd,
                        heartRate: hr,
                        altitudeMeters: ele
                    )
                )
            }
        }

        // Fallback to `geoPolylineDTO.polyline` if `directLatitude/Longitude` were omitted from `details`
        if rawRoute.isEmpty,
           let polyDTO = GarminJSON.dict(chartDict?["geoPolylineDTO"]) ?? GarminJSON.dict(activityDict?["geoPolylineDTO"]),
           let polyArr = polyDTO["polyline"] as? [[String: Any]]
        {
            for (pIdx, pt) in polyArr.enumerated() {
                if let lat = GarminJSON.double(pt["lat"]),
                   let lon = GarminJSON.double(pt["lon"]),
                   abs(lat) > 0.01, abs(lat) <= 90,
                   abs(lon) > 0.01, abs(lon) <= 180
                {
                    rawRoute.append(
                        ActivityRoutePoint(
                            id: pIdx,
                            latitude: lat,
                            longitude: lon,
                            speedMetersPerSecond: GarminJSON.double(pt["speed"]),
                            heartRate: nil,
                            altitudeMeters: GarminJSON.double(pt["altitude"])
                        )
                    )
                }
            }
        }

        // Compute 1km markers along full rawRoute before downsampling
        var kmMarkers: [ActivityKilometerMarker] = []
        if rawRoute.count >= 2 {
            var accMeters = 0.0
            var nextKm = 1
            for i in 1..<rawRoute.count {
                let prev = CLLocation(latitude: rawRoute[i - 1].latitude, longitude: rawRoute[i - 1].longitude)
                let curr = CLLocation(latitude: rawRoute[i].latitude, longitude: rawRoute[i].longitude)
                let seg = curr.distance(from: prev)
                if seg > 0 && seg < 2000 {
                    accMeters += seg
                    while accMeters >= Double(nextKm) * 1000.0 && kmMarkers.count < 45 {
                        kmMarkers.append(
                            ActivityKilometerMarker(
                                id: nextKm,
                                latitude: rawRoute[i].latitude,
                                longitude: rawRoute[i].longitude
                            )
                        )
                        nextKm += 1
                    }
                }
            }
        }

        let compactRoute: [ActivityRoutePoint] = {
            let maxPts = 220
            guard rawRoute.count > maxPts else { return rawRoute }
            let step = Double(rawRoute.count - 1) / Double(maxPts - 1)
            return (0..<maxPts).map { idx in
                rawRoute[min(rawRoute.count - 1, Int((Double(idx) * step).rounded()))]
            }
        }()

        return (
            hrVals,
            pwrVals,
            spdVals,
            eleVals,
            cadVals,
            gctVals,
            !pwrVals.isEmpty,
            rows.count,
            compactRoute,
            kmMarkers
        )
    }

    nonisolated static func chinesePrimaryBenefit(_ rawLabel: String?) -> String {
        switch (rawLabel ?? "").uppercased() {
        case "RECOVERY": "恢复训练 · Recovery"
        case "AEROBIC_BASE", "BASE": "有氧基础 · Base"
        case "TEMPO": "节奏训练 · Tempo"
        case "LACTATE_THRESHOLD", "THRESHOLD": "乳酸阈值 · Threshold"
        case "VO2MAX": "最大摄氧量 · VO2 Max"
        case "ANAEROBIC_CAPACITY": "无氧耐力 · Anaerobic"
        case "SPEED", "SPRINT": "冲刺爆发 · Sprint"
        default: "有氧耐力推进"
        }
    }

    // MARK: - Private Timestamp Formatting Helpers

    nonisolated private static func formatISODate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    nonisolated private static func formatLocalISOTimestamp(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = .current
        fmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.00"
        return fmt.string(from: date)
    }

    nonisolated private static func formatGMTISOTimestamp(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.00"
        return fmt.string(from: date)
    }

    nonisolated private static func formatLocalStringHHMM(_ raw: String?) -> String? {
        guard let raw else { return nil }
        if let tIdx = raw.firstIndex(of: "T") {
            let sub = raw[raw.index(after: tIdx)...].prefix(5)
            return sub.count == 5 ? String(sub) : nil
        }
        if raw.count >= 16 {
            let idx11 = raw.index(raw.startIndex, offsetBy: 11)
            let sub = raw[idx11...].prefix(5)
            return sub.count == 5 ? String(sub) : nil
        }
        return nil
    }
}
