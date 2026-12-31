import CoreLocation
import MapKit
import Photos
import SwiftUI
import UIKit

// MARK: - 1. Native MapKit Color-Graded Outdoor GPS Route Card

enum RouteColorMetric: String, CaseIterable, Identifiable {
    case pace = "按配速着色"
    case heartRate = "按心率着色"

    var id: String { rawValue }
}

struct ActivityRouteMapCard: View {
    let routePoints: [ActivityRoutePoint]
    let kmMarkers: [ActivityKilometerMarker]

    @State private var colorMetric: RouteColorMetric = .pace
    @State private var cameraPosition: MapCameraPosition = .automatic

    private struct ColoredSegment: Identifiable {
        let id: Int
        let coords: [CLLocationCoordinate2D]
        let color: Color
    }

    private var coloredSegments: [ColoredSegment] {
        guard routePoints.count >= 2 else { return [] }
        let chunkCount = min(36, max(1, routePoints.count - 1))
        let chunkSize = max(1, (routePoints.count - 1) / chunkCount)

        let metricValues: [Double] = routePoints.compactMap { pt in
            switch colorMetric {
            case .pace: pt.speedMetersPerSecond
            case .heartRate: pt.heartRate
            }
        }
        let minVal = metricValues.min() ?? 0
        let maxVal = metricValues.max() ?? 1
        let span = max(0.001, maxVal - minVal)

        var out: [ColoredSegment] = []
        var idx = 0
        var segID = 0
        while idx < routePoints.count - 1 {
            let endIdx = min(routePoints.count - 1, idx + chunkSize)
            let slice = routePoints[idx...endIdx]
            let coords = slice.map(\.coordinate)

            let sampleVal: Double? = switch colorMetric {
            case .pace: slice.compactMap(\.speedMetersPerSecond).first
            case .heartRate: slice.compactMap(\.heartRate).first
            }

            let norm: Double = if let sampleVal, !metricValues.isEmpty {
                min(1.0, max(0.0, (sampleVal - minVal) / span))
            } else {
                Double(idx) / Double(max(1, routePoints.count - 1))
            }

            let segColor: Color = if norm < 0.36 {
                CarbonTheme.secondary
            } else if norm < 0.70 {
                CarbonTheme.tertiary
            } else {
                CarbonTheme.primary
            }

            out.append(ColoredSegment(id: segID, coords: coords, color: segColor))
            segID += 1
            idx = endIdx
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text(tr("GPS 户外轨迹地图", "GPS Outdoor Route"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    ForEach(RouteColorMetric.allCases) { mode in
                        let active = colorMetric == mode
                        Button {
                            CarbonHaptics.selection()
                            withAnimation(CarbonTheme.Motion.stateChange) {
                                colorMetric = mode
                            }
                        } label: {
                            Text(mode == .pace ? tr("配速", "Pace") : tr("心率", "HR"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(active ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Map(position: $cameraPosition) {
                ForEach(coloredSegments) { seg in
                    MapPolyline(coordinates: seg.coords)
                        .stroke(seg.color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                }

                if let first = routePoints.first {
                    Annotation(tr("起点", "Start"), coordinate: first.coordinate) {
                        ZStack {
                            Circle().fill(CarbonTheme.secondary.opacity(0.30)).frame(width: 22, height: 22)
                            Circle().fill(CarbonTheme.secondary).frame(width: 10, height: 10)
                                .overlay { Circle().strokeBorder(CarbonTheme.surface, lineWidth: 2) }
                        }
                    }
                }

                ForEach(selectedKmMarkers) { km in
                    Annotation("\(km.id)km", coordinate: CLLocationCoordinate2D(latitude: km.latitude, longitude: km.longitude)) {
                        Text("\(km.id)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(CarbonTheme.onSurface)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(CarbonTheme.surfaceContainerHigh.opacity(0.92), in: Capsule())
                            .overlay { Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1) }
                    }
                }

                if let last = routePoints.last, routePoints.count >= 3 {
                    Annotation(tr("终点", "Finish"), coordinate: last.coordinate) {
                        ZStack {
                            Circle().fill(CarbonTheme.primary.opacity(0.32)).frame(width: 24, height: 24)
                            Image(systemName: "flag.checkered")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 16, height: 16)
                                .background(CarbonTheme.primary, in: Circle())
                        }
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            .frame(height: 215)
            .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                    .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
            }

            HStack(spacing: CarbonTheme.Spacing.md) {
                legendDot(CarbonTheme.secondary, colorMetric == .pace ? tr("轻松配速", "Easy") : tr("有氧低心率", "Low HR"))
                legendDot(CarbonTheme.tertiary, colorMetric == .pace ? tr("节奏巡航", "Tempo") : tr("阈值区间", "Threshold"))
                legendDot(CarbonTheme.primary, colorMetric == .pace ? tr("高速冲刺", "Fast") : tr("峰值高心率", "Peak HR"))
                Spacer()
                Text(tr("\(routePoints.count) 轨迹点", "\(routePoints.count) pts"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary)
        .onAppear {
            fitMapRegion()
        }
    }

    private var selectedKmMarkers: [ActivityKilometerMarker] {
        guard kmMarkers.count > 10 else { return kmMarkers }
        let step = max(2, kmMarkers.count / 8)
        return kmMarkers.filter { $0.id % step == 0 || $0.id == kmMarkers.last?.id }
    }

    private func fitMapRegion() {
        guard !routePoints.isEmpty else { return }
        let lats = routePoints.map(\.latitude)
        let lons = routePoints.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max()
        else { return }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) * 0.5,
            longitude: (minLon + maxLon) * 0.5
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.004, (maxLat - minLat) * 1.38),
            longitudeDelta: max(0.004, (maxLon - minLon) * 1.38)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 11))
                .lineLimit(1)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
        }
    }
}

// MARK: - 2. Activity Rename & Shoe Binding Modal Sheet

struct ActivityEditAndGearSheet: View {
    let store: CarbonTrackStore
    let activityID: String
    let currentTitle: String
    let currentGearUUID: String?
    var allowGearBinding: Bool = true
    @Environment(\.dismiss) private var dismiss

    @State private var draftTitle: String = ""
    @State private var pickedGearID: String? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                        Text(tr("活动名称", "Activity Name"))
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onSurface)
                        TextField(tr("输入活动名称", "Enter activity name"), text: $draftTitle)
                            .font(CarbonTheme.Typography.bodyMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                            .padding(12)
                            .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                            .overlay {
                                RoundedRectangle(cornerRadius: CarbonTheme.Radius.md)
                                    .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                            }
                    }
                    .carbonCard()

                    if allowGearBinding {
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                            HStack {
                                Text(tr("关联跑鞋 / 运动装备", "Link Shoes / Gear"))
                                    .font(CarbonTheme.Typography.titleMd)
                                    .foregroundStyle(CarbonTheme.onSurface)
                                Spacer()
                                Text(tr("同步佳明装备库", "Garmin Gear"))
                                    .font(CarbonTheme.Typography.bodySm)
                                    .foregroundStyle(CarbonTheme.primary)
                            }

                            if store.snapshot.gearItems.isEmpty {
                                Text(tr("当前账号暂无已录入装备。", "No gear items found on this Garmin account."))
                                    .font(CarbonTheme.Typography.bodySm)
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            } else {
                                ForEach(store.snapshot.gearItems) { gear in
                                    let isChosen = pickedGearID == gear.id
                                    Button {
                                        CarbonHaptics.selection()
                                        pickedGearID = gear.id
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("\(gear.brandName) \(gear.modelName)")
                                                    .font(CarbonTheme.Typography.bodyMd.weight(.semibold))
                                                    .foregroundStyle(CarbonTheme.onSurface)
                                                Text(tr(String(format: "%@ · 累计 %.1f / %.0f km", gear.displayName, gear.totalDistanceKm, gear.maxDistanceKm), String(format: "%@ · %.1f / %.0f km", gear.displayName, gear.totalDistanceKm, gear.maxDistanceKm)))
                                                    .font(CarbonTheme.Typography.bodySm)
                                                    .monospacedDigit()
                                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                            }
                                            Spacer()
                                            Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 19))
                                                .foregroundStyle(isChosen ? CarbonTheme.primary : CarbonTheme.outline)
                                        }
                                        .padding(CarbonTheme.Spacing.md)
                                        .background(
                                            isChosen ? CarbonTheme.primary.opacity(0.12) : CarbonTheme.surfaceContainerHigh,
                                            in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md)
                                        )
                                        .overlay {
                                            RoundedRectangle(cornerRadius: CarbonTheme.Radius.md)
                                                .strokeBorder(isChosen ? CarbonTheme.primary : CarbonTheme.outlineVariant, lineWidth: 1)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .carbonCard()
                    }

                    Button {
                        Task {
                            if draftTitle != currentTitle && !draftTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                                await store.renameActivity(activityID: activityID, newName: draftTitle)
                            }
                            if let pickedGearID,
                               pickedGearID != currentGearUUID,
                               let gear = store.snapshot.gearItems.first(where: { $0.id == pickedGearID })
                            {
                                await store.bindGear(gear, toActivityID: activityID)
                            }
                            dismiss()
                        }
                    } label: {
                        Text(tr("保存并同步至\(store.activeGarminRegion.displayName)", "Save & Sync to \(store.activeGarminRegion.displayName)"))
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(CarbonTheme.primary, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                }
                .padding(CarbonTheme.Spacing.pageMargin)
            }
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle(tr("重命名活动", "Edit Activity"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("关闭", "Close")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
        }
        .onAppear {
            draftTitle = currentTitle
            pickedGearID = currentGearUUID
        }
    }
}

// MARK: - 3. Sport-Adaptive Workout Poster Domain, Builder & Multi-Theme Studio

nonisolated enum PosterSportDomain: String, CaseIterable, Equatable, Sendable {
    case strength           // 力量抗阻：双面肌群热力图 + 核心动作/峰值组 + 容量/组次/净做功 + 肌群刺激分布（零心率干扰）
    case outdoorRun         // 户外路跑/越野：配速着色真实 GPS 地图 + 距离/移动用时/配速/功率·爬升 + 心率区间·最快圈
    case indoorRun          // 室内跑步机：心率×功率/配速双通道遥测波形 + 距离/用时/配速/步频·功率 + 心率区间·最快圈
    case cycling            // 骑行：GPS 路线或功率速度波形 + 距离/移动用时/均速(km/h)/功率·爬升 + 心率区间
    case cardioAndSport     // 爬楼机/HIIT/网球/球类/有氧器械：场地轨迹或燃脂冲刺波形 + 消耗/时长/移动或TE/峰值心率 + 高燃区间

    var modeBadgeText: String {
        switch self {
        case .strength: tr("力量专版 · 肌群与容量", "Strength · Muscle & Volume")
        case .outdoorRun: tr("户外路跑 · GPS 轨迹", "Outdoor Run · GPS Route")
        case .indoorRun: tr("室内跑步 · 双通道遥测", "Indoor Run · Dual Telemetry")
        case .cycling: tr("骑行专版 · 速度与功率", "Cycling · Speed & Power")
        case .cardioAndSport: tr("燃脂竞技 · 强度与能耗", "Cardio & Sport · Burn")
        }
    }

    var modeIcon: String {
        switch self {
        case .strength: "dumbbell.fill"
        case .outdoorRun: "figure.run"
        case .indoorRun: "figure.run.treadmill"
        case .cycling: "bicycle"
        case .cardioAndSport: "flame.fill"
        }
    }
}

nonisolated struct StrengthLiftHighlight: Equatable, Identifiable, Sendable {
    var id: String
    var rankText: String
    var title: String
    var primaryMetric: String
    var subMetric: String
}

nonisolated struct PosterBreakdownSegment: Equatable, Identifiable, Sendable {
    var id: String
    var fraction: Double
    var accentRole: MetricAccentRole
}

enum PosterLayoutStyle: String, CaseIterable, Identifiable, Sendable {
    case telemetryCard = "赛道仪表"
    case editorialHero = "杂志大片"
    case superbikeHUD = "机车转速盘"

    var id: String { rawValue }

    func localizedTitle(for domain: PosterSportDomain) -> String {
        switch (self, domain) {
        case (.telemetryCard, .strength): tr("肌群热力", "Muscle HUD")
        case (.telemetryCard, _): tr("赛道仪表", "Telemetry")
        case (.editorialHero, _): tr("杂志大片", "Editorial")
        case (.superbikeHUD, .strength): tr("容量表盘", "Tonnage")
        case (.superbikeHUD, _): tr("机车转速盘", "Tach HUD")
        }
    }

    var sfSymbol: String {
        switch self {
        case .telemetryCard: "rectangle.grid.2x2.fill"
        case .editorialHero: "textformat.size.larger"
        case .superbikeHUD: "gauge.with.dots.needle.67percent"
        }
    }
}

enum PosterColorTheme: String, CaseIterable, Identifiable, Sendable {
    case racingCarbon = "竞速碳黑"
    case ceramicWhite = "赛道陶瓷白"
    case obsidianGold = "暗金黑曜"
    case emeraldNight = "极光翡翠"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .racingCarbon: tr("竞速碳黑", "Racing Carbon")
        case .ceramicWhite: tr("赛道陶瓷白", "Ceramic White")
        case .obsidianGold: tr("暗金黑曜", "Obsidian Gold")
        case .emeraldNight: tr("极光翡翠", "Emerald Night")
        }
    }

    struct Palette: Sendable {
        let canvas: Color
        let well: Color
        let pod: Color
        let border: Color
        let primary: Color
        let onPrimary: Color
        let secondary: Color
        let tertiary: Color
        let hr: Color
        let textPrimary: Color
        let textMuted: Color
        let isDarkSurface: Bool
    }

    var palette: Palette {
        switch self {
        case .racingCarbon:
            Palette(
                canvas: Color(hex: 0x151519),
                well: Color(hex: 0x0C0C0F),
                pod: Color(hex: 0x202026),
                border: Color(hex: 0x31313A),
                primary: Color(hex: 0xFF5541),
                onPrimary: Color(hex: 0x0E0E11),
                secondary: Color(hex: 0x4EDEA3),
                tertiary: Color(hex: 0xFFB95F),
                hr: Color(hex: 0xFF7B6B),
                textPrimary: Color(hex: 0xF3F2F7),
                textMuted: Color(hex: 0xA09EA8),
                isDarkSurface: true
            )
        case .ceramicWhite:
            Palette(
                canvas: Color(hex: 0xFFFFFF),
                well: Color(hex: 0xEEF1F6),
                pod: Color(hex: 0xF3F5FA),
                border: Color(hex: 0xDCE1EC),
                primary: Color(hex: 0xD91E18),
                onPrimary: Color(hex: 0xFFFFFF),
                secondary: Color(hex: 0x009663),
                tertiary: Color(hex: 0xC47000),
                hr: Color(hex: 0xDC2626),
                textPrimary: Color(hex: 0x13151A),
                textMuted: Color(hex: 0x5C6270),
                isDarkSurface: false
            )
        case .obsidianGold:
            Palette(
                canvas: Color(hex: 0x111115),
                well: Color(hex: 0x09090C),
                pod: Color(hex: 0x1B1A20),
                border: Color(hex: 0x383124),
                primary: Color(hex: 0xF5B947),
                onPrimary: Color(hex: 0x14110A),
                secondary: Color(hex: 0xE5C878),
                tertiary: Color(hex: 0xFF7849),
                hr: Color(hex: 0xF59E0B),
                textPrimary: Color(hex: 0xF7F3EA),
                textMuted: Color(hex: 0xA8A090),
                isDarkSurface: true
            )
        case .emeraldNight:
            Palette(
                canvas: Color(hex: 0x0B131C),
                well: Color(hex: 0x070D14),
                pod: Color(hex: 0x12202E),
                border: Color(hex: 0x1F3448),
                primary: Color(hex: 0x2EE59D),
                onPrimary: Color(hex: 0x041F14),
                secondary: Color(hex: 0x38BDF8),
                tertiary: Color(hex: 0xFBBF24),
                hr: Color(hex: 0xFF6B6B),
                textPrimary: Color(hex: 0xECF6FF),
                textMuted: Color(hex: 0x8BA4BD),
                isDarkSurface: true
            )
        }
    }

    var anatomicalMusclePalette: AnatomicalMusclePalette {
        let pal = palette
        switch self {
        case .racingCarbon:
            return AnatomicalMusclePalette(
                primaryHi: Color(hex: 0xFF8370),
                primaryCore: pal.primary,
                primaryRim: Color(hex: 0xFFA799),
                secondaryHi: Color(hex: 0xFFD28E),
                secondaryCore: pal.tertiary,
                secondaryRim: Color(hex: 0xFFE3B8),
                baseBodyTop: Color(hex: 0x24252D),
                baseBodyBottom: Color(hex: 0x17181E),
                inactiveMuscleFill: Color(hex: 0x2B2C35),
                fasciaStroke: Color(hex: 0x111216),
                chassisRimStroke: Color(hex: 0x3E404C),
                gridHairline: pal.border.opacity(0.55)
            )
        case .ceramicWhite:
            return AnatomicalMusclePalette(
                primaryHi: Color(hex: 0xF24941),
                primaryCore: pal.primary,
                primaryRim: Color(hex: 0xB81611),
                secondaryHi: Color(hex: 0xE8941E),
                secondaryCore: pal.tertiary,
                secondaryRim: Color(hex: 0x9E5900),
                baseBodyTop: Color(hex: 0xDFE4EE),
                baseBodyBottom: Color(hex: 0xD0D7E5),
                inactiveMuscleFill: Color(hex: 0xD5DCE9),
                fasciaStroke: Color(hex: 0xF4F6FB),
                chassisRimStroke: Color(hex: 0xB5BFD0),
                gridHairline: pal.border.opacity(0.75)
            )
        case .obsidianGold:
            return AnatomicalMusclePalette(
                primaryHi: Color(hex: 0xFFD47A),
                primaryCore: pal.primary,
                primaryRim: Color(hex: 0xFFE4A8),
                secondaryHi: Color(hex: 0xFF9C78),
                secondaryCore: pal.tertiary,
                secondaryRim: Color(hex: 0xFFB89E),
                baseBodyTop: Color(hex: 0x24211D),
                baseBodyBottom: Color(hex: 0x171513),
                inactiveMuscleFill: Color(hex: 0x2C2822),
                fasciaStroke: Color(hex: 0x11100E),
                chassisRimStroke: Color(hex: 0x453D30),
                gridHairline: pal.border.opacity(0.55)
            )
        case .emeraldNight:
            return AnatomicalMusclePalette(
                primaryHi: Color(hex: 0x6FF2BE),
                primaryCore: pal.primary,
                primaryRim: Color(hex: 0x9EF7D3),
                secondaryHi: Color(hex: 0xFCD564),
                secondaryCore: pal.tertiary,
                secondaryRim: Color(hex: 0xFDE496),
                baseBodyTop: Color(hex: 0x152536),
                baseBodyBottom: Color(hex: 0x0E1926),
                inactiveMuscleFill: Color(hex: 0x1B2E42),
                fasciaStroke: Color(hex: 0x09111A),
                chassisRimStroke: Color(hex: 0x29445E),
                gridHairline: pal.border.opacity(0.55)
            )
        }
    }
}

nonisolated struct ActivityPosterData: Sendable {
    var domain: PosterSportDomain
    var userName: String
    var deviceCode: String
    var title: String
    var subtitle: String
    var benefitBadge: String
    var metaLineText: String?

    // 2x2 Domain-Tailored Core Metrics
    var primaryLabel: String
    var primaryValue: String
    var secondLabel: String
    var secondValue: String
    var thirdLabel: String
    var thirdValue: String
    var fourthLabel: String
    var fourthValue: String

    // Visual Stage Data
    var routePoints: [ActivityRoutePoint] = []
    var primarySeries: [Double] = []
    var secondarySeries: [Double] = []
    var wellTopLeftBadge: String? = nil
    var wellTopRightBadge: String? = nil
    var muscleActivations: [MuscleActivationItem] = []
    var strengthHighlights: [StrengthLiftHighlight] = []
    var strengthHighlightsHeader: String = ""

    // Bottom Breakdown Bar (Muscle Split for Strength; HR/Split Zones for Endurance/Cardio)
    var breakdownTitle: String
    var breakdownTrailingText: String? = nil
    var breakdownSegments: [PosterBreakdownSegment] = []
    var breakdownLegendItems: [String] = []

    // Radial Tachometer & Brand Footer
    var tachometerCenterSubtext: String
    var tachometerProgress: Double = 0.82
    var footerNoteText: String
    var regionHost: String = "GARMIN.CN"
}

// MARK: - 4. Domain-Intelligent Activity Poster Builder (Testable Pure Mapper)

nonisolated enum ActivityPosterBuilder {
    static func classifyDomain(sportTypeKey: String, title: String, routeCount: Int) -> PosterSportDomain {
        let key = sportTypeKey.lowercased()
        let lowerTitle = title.lowercased()
        if key.contains("strength") || lowerTitle.contains("力量") {
            return .strength
        }
        if key.contains("cycl") || key.contains("bik") || lowerTitle.contains("骑") {
            return .cycling
        }
        let isRunning = key.contains("run") || key.contains("jog") || key.contains("marathon")
            || lowerTitle.contains("跑")
        if isRunning {
            let isExplicitIndoor = key.contains("treadmill") || key.contains("indoor") || lowerTitle.contains("跑步机") || lowerTitle.contains("室内")
            return (routeCount >= 3 && !isExplicitIndoor) ? .outdoorRun : .indoorRun
        }
        return .cardioAndSport
    }

    /// Formats raw `"20784 kg"` or `"720 kg"` into `"20,784 kg"` while preserving `"自重训练"` / `"Bodyweight"`.
    static func formatVolumeText(_ raw: String) -> String {
        let digits = raw.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        if raw.lowercased().contains("kg"), let kg = Int(digits), kg > 0 {
            return "\(GarminFormatter.groupedInteger(kg)) kg"
        }
        return tl(raw)
    }

    static func parseNumericKg(_ raw: String) -> Double {
        let cleaned = raw
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "kg", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(cleaned) ?? 0
    }

    static func extractCaloriesText(from raw: String) -> String? {
        let pattern = #"(\d[\d,]*)\s*kcal"#
        guard let range = raw.range(of: pattern, options: .regularExpression) else { return nil }
        let value = String(raw[range]).replacingOccurrences(of: " ", with: " ")
        return value.contains("kcal") ? value : nil
    }

    static func extractClockText(from raw: String) -> String? {
        let pattern = #"\d{1,2}:\d{2}(?::\d{2})?"#
        guard let range = raw.range(of: pattern, options: .regularExpression) else { return nil }
        return String(raw[range])
    }

    // MARK: Build Strength Training Poster (Zero Heart Rate Clutter!)

    static func fromStrength(
        detail: StrengthActivityDetail,
        snapshot: TelemetrySnapshot,
        region: GarminRegion
    ) -> ActivityPosterData {
        let genericTokens: Set<String> = ["自由力量动作", "Strength Exercise", "CORE", "FREE", "UNKNOWN", ""]
        let namedSets = detail.sets.filter { set in
            !genericTokens.contains(set.exerciseName.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let hasNamedExercises = !namedSets.isEmpty

        let computedVolKg = detail.sets.reduce(0.0) { $0 + $1.weightKg * Double(max(1, $1.repsCount)) }
        let rawVolKg = max(computedVolKg, parseNumericKg(detail.totalVolumeText))
        let formattedVolume = rawVolKg > 0
            ? "\(GarminFormatter.groupedInteger(Int(rawVolKg.rounded()))) kg"
            : tr("自重抗阻", "Bodyweight")

        let activeSetCount = max(detail.sets.count, Int(detail.activeSetsText.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()) ?? 0)
        let totalRepsCount = max(
            detail.sets.reduce(0) { $0 + $1.repsCount },
            Int(detail.totalRepsText.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()) ?? 0
        )
        let peakWeightKg = detail.sets.map(\.weightKg).max() ?? 0
        let workClock = extractClockText(from: detail.workDurationText)
        let kcalText = extractCaloriesText(from: detail.teAndCaloriesText)

        // Anatomical Muscle Activations: use parsed exercises when available; if all sets were generic auto-sets,
        // display a balanced full-body resistance activation profile instead of leaving 80% of the body blank.
        let resolvedActivations: [MuscleActivationItem] = {
            if hasNamedExercises && !detail.muscleActivations.isEmpty {
                return detail.muscleActivations
            }
            let baseSets = max(2, activeSetCount / 5)
            let baseReps = max(12, totalRepsCount / 5)
            return [
                MuscleActivationItem(group: .chest, intensity: 0.92, setsCount: baseSets, repsCount: baseReps, isPrimary: true),
                MuscleActivationItem(group: .back, intensity: 0.88, setsCount: baseSets, repsCount: baseReps, isPrimary: true),
                MuscleActivationItem(group: .shoulders, intensity: 0.76, setsCount: max(1, baseSets - 1), repsCount: max(8, baseReps - 10), isPrimary: true),
                MuscleActivationItem(group: .quads, intensity: 0.68, setsCount: max(1, baseSets - 1), repsCount: max(8, baseReps - 10), isPrimary: true),
                MuscleActivationItem(group: .core, intensity: 0.50, setsCount: max(1, baseSets / 2), repsCount: max(6, baseReps / 2), isPrimary: false),
                MuscleActivationItem(group: .biceps, intensity: 0.46, setsCount: max(1, baseSets / 2), repsCount: max(6, baseReps / 2), isPrimary: false),
                MuscleActivationItem(group: .triceps, intensity: 0.46, setsCount: max(1, baseSets / 2), repsCount: max(6, baseReps / 2), isPrimary: false),
                MuscleActivationItem(group: .glutes, intensity: 0.44, setsCount: max(1, baseSets / 2), repsCount: max(6, baseReps / 2), isPrimary: false),
            ]
        }()

        // Top-Right Badge: Target Muscles or Tonnage Badge (NEVER "有氧基础 · Base"!)
        let focusBadge: String = {
            if hasNamedExercises {
                let topNames = resolvedActivations.prefix(2).map { shortMuscleTag($0.group) }
                if !topNames.isEmpty {
                    return tr("\(topNames.joined(separator: " · ")) 主攻", topNames.joined(separator: " · "))
                }
            }
            if rawVolKg >= 1000 {
                return tr(
                    String(format: "抗阻容量 · %.1ft", rawVolKg / 1000.0),
                    String(format: "Volume · %.1ft", rawVolKg / 1000.0)
                )
            }
            return tr("肌力抗阻 · \(max(1, activeSetCount))组", "Strength · \(max(1, activeSetCount)) Sets")
        }()

        // Meta Line (Work Time + Peak Load + Calories — ZERO "有氧 TE 0.0"!)
        var metaParts: [String] = []
        if let workClock, workClock != "00:00" {
            metaParts.append(tr("净做功 \(workClock)", "Work \(workClock)"))
        }
        if peakWeightKg > 0.1 {
            metaParts.append(tr(String(format: "峰值 %.1f kg", peakWeightKg), String(format: "Peak %.1f kg", peakWeightKg)))
        }
        if let kcalText {
            metaParts.append(tr("消耗 \(kcalText)", kcalText))
        }
        let metaLine = metaParts.isEmpty ? nil : metaParts.joined(separator: " · ")

        // Right-pane / Editorial Highlights inside the Strength Stage:
        // Case A: Named movements -> Top 3 Signature Lifts aggregated by exercise
        // Case B: Unlabeled wrist auto-sets -> Top 3 Tonnage & Work-Density Highlights
        let (highlightsHeader, highlights): (String, [StrengthLiftHighlight]) = {
            if hasNamedExercises {
                struct Agg {
                    var name: String
                    var sets: Int = 0
                    var totalReps: Int = 0
                    var maxWeight: Double = 0
                    var bestRepsAtMax: Int = 0
                    var volume: Double = 0
                }
                var byName: [String: Agg] = [:]
                for s in namedSets {
                    let locName = tl(s.exerciseName)
                    var cur = byName[locName] ?? Agg(name: locName)
                    cur.sets += 1
                    cur.totalReps += s.repsCount
                    cur.volume += s.weightKg * Double(max(1, s.repsCount))
                    if s.weightKg > cur.maxWeight || (abs(s.weightKg - cur.maxWeight) < 0.05 && s.repsCount > cur.bestRepsAtMax) {
                        cur.maxWeight = s.weightKg
                        cur.bestRepsAtMax = s.repsCount
                    }
                    byName[locName] = cur
                }
                let ranked = byName.values.sorted { lhs, rhs in
                    if abs(lhs.volume - rhs.volume) > 0.5 { return lhs.volume > rhs.volume }
                    return lhs.sets > rhs.sets
                }
                let items = ranked.prefix(3).enumerated().map { idx, agg in
                    let prim = agg.maxWeight > 0.1
                        ? String(format: "%.0fkg × %d", agg.maxWeight, max(1, agg.bestRepsAtMax))
                        : tr("自重 × \(agg.totalReps)次", "BW × \(agg.totalReps)")
                    let sub = agg.volume > 0
                        ? tr("\(agg.sets)组 · \(GarminFormatter.groupedInteger(Int(agg.volume.rounded())))kg", "\(agg.sets)s · \(GarminFormatter.groupedInteger(Int(agg.volume.rounded())))kg")
                        : tr("共 \(agg.sets) 组", "\(agg.sets) sets")
                    return StrengthLiftHighlight(
                        id: "lift-\(idx)",
                        rankText: String(format: "%02d", idx + 1),
                        title: agg.name,
                        primaryMetric: prim,
                        subMetric: sub
                    )
                }
                return (tr("主项动作榜", "TOP LIFTS"), items)
            } else {
                var items: [StrengthLiftHighlight] = []
                if let bestSet = detail.sets.max(by: { ($0.weightKg * 100 + Double($0.repsCount)) < ($1.weightKg * 100 + Double($1.repsCount)) }),
                   bestSet.weightKg > 0.1
                {
                    items.append(
                        StrengthLiftHighlight(
                            id: "peak-set",
                            rankText: "01",
                            title: tr("峰值负重组", "Peak Set"),
                            primaryMetric: String(format: "%.1fkg × %d", bestSet.weightKg, bestSet.repsCount),
                            subMetric: bestSet.setNumberText
                        )
                    )
                }
                if activeSetCount > 0 && rawVolKg > 0 {
                    let avgSetVol = Int((rawVolKg / Double(activeSetCount)).rounded())
                    let avgReps = Int((Double(totalRepsCount) / Double(activeSetCount)).rounded())
                    items.append(
                        StrengthLiftHighlight(
                            id: "avg-vol",
                            rankText: items.isEmpty ? "01" : "02",
                            title: tr("组均容量", "Avg / Set"),
                            primaryMetric: "\(GarminFormatter.groupedInteger(avgSetVol)) kg",
                            subMetric: tr("均 \(avgReps) 次/组", "~\(avgReps) reps/set")
                        )
                    )
                }
                let totalWorkSec = detail.sets.reduce(0) { $0 + $1.workSeconds }
                items.append(
                    StrengthLiftHighlight(
                        id: "work-tut",
                        rankText: String(format: "%02d", items.count + 1),
                        title: tr("净做功负荷", "Time Under Tension"),
                        primaryMetric: workClock ?? (totalWorkSec > 0 ? GarminFormatter.mmss(seconds: totalWorkSec) : detail.durationBadgeText),
                        subMetric: kcalText ?? tr("\(activeSetCount) 组抗阻", "\(activeSetCount) active sets")
                    )
                )
                return (tr("抗阻强度摘要", "LOAD HIGHLIGHTS"), Array(items.prefix(3)))
            }
        }()

        // Muscle Distribution Segments (replaces Heart Rate Zone Bar!)
        let topMuscles = Array(resolvedActivations.prefix(4))
        let weightSum = max(0.01, topMuscles.reduce(0.0) { $0 + Double(max(1, $1.setsCount)) * $1.intensity })
        let roles: [MetricAccentRole] = [.primary, .tertiary, .secondary, .neutral]
        let segments: [PosterBreakdownSegment] = topMuscles.enumerated().map { idx, item in
            let w = (Double(max(1, item.setsCount)) * item.intensity) / weightSum
            return PosterBreakdownSegment(
                id: item.id,
                fraction: w,
                accentRole: roles[min(roles.count - 1, idx)]
            )
        }
        let legendItems: [String] = topMuscles.prefix(3).map { item in
            if hasNamedExercises {
                return tr("\(item.group.chineseName) \(item.setsCount)组", "\(item.group.chineseName) \(item.setsCount)s")
            }
            let pct = Int(((Double(max(1, item.setsCount)) * item.intensity / weightSum) * 100).rounded())
            return "\(item.group.chineseName) \(pct)%"
        }

        let workAndTotalValue: String = if let workClock, workClock != "00:00" {
            "\(workClock) / \(detail.durationBadgeText)"
        } else {
            detail.durationBadgeText
        }

        let setsText = tr("\(max(1, activeSetCount)) 组", "\(max(1, activeSetCount)) sets")
        let repsText = tr("\(GarminFormatter.groupedInteger(totalRepsCount)) 次", "\(GarminFormatter.groupedInteger(totalRepsCount)) reps")
        let tachProgress = min(0.95, max(0.48, rawVolKg > 0 ? (0.48 + min(0.47, rawVolKg / 26000.0)) : (0.45 + min(0.45, Double(activeSetCount) / 30.0))))

        return ActivityPosterData(
            domain: .strength,
            userName: tl(snapshot.userFullName),
            deviceCode: snapshot.deviceModelCode,
            title: tl(detail.title),
            subtitle: tl(detail.subtitle),
            benefitBadge: focusBadge,
            metaLineText: metaLine,
            primaryLabel: rawVolKg > 0 ? tr("训练总容量", "Total Volume") : tr("累计完成次数", "Total Reps"),
            primaryValue: rawVolKg > 0 ? formattedVolume : repsText,
            secondLabel: tr("有效组数", "Active Sets"),
            secondValue: setsText,
            thirdLabel: rawVolKg > 0 ? tr("累计次数", "Total Reps") : tr("训练总用时", "Duration"),
            thirdValue: rawVolKg > 0 ? repsText : detail.durationBadgeText,
            fourthLabel: (workClock != nil && workClock != "00:00") ? tr("净做功 / 总时长", "Work / Total") : tr("训练总时长", "Session Time"),
            fourthValue: workAndTotalValue,
            muscleActivations: resolvedActivations,
            strengthHighlights: highlights,
            strengthHighlightsHeader: highlightsHeader,
            breakdownTitle: hasNamedExercises ? tr("目标肌群刺激分布", "Target Muscle Split") : tr("全身抗阻肌群分布", "Full-Body Muscle Load"),
            breakdownTrailingText: peakWeightKg > 0.1
                ? tr(String(format: "单组最高 %.1f kg", peakWeightKg), String(format: "Peak %.1f kg", peakWeightKg))
                : (kcalText ?? setsText),
            breakdownSegments: segments,
            breakdownLegendItems: legendItems,
            tachometerCenterSubtext: "\(setsText) · \(repsText)",
            tachometerProgress: tachProgress,
            footerNoteText: tr("CarbonTrack · 腕部动作与抗阻容量遥测", "CarbonTrack · Strength Volume Telemetry"),
            regionHost: region.domainSuffix.uppercased()
        )
    }

    // MARK: Build Outdoor Run / Indoor Run / Cycling / Cardio & Court Sport Poster

    static func fromActivity(
        detail: RunningActivityDetail,
        snapshot: TelemetrySnapshot,
        region: GarminRegion
    ) -> ActivityPosterData {
        let domain = classifyDomain(
            sportTypeKey: detail.sportTypeKey,
            title: detail.title,
            routeCount: detail.routePoints.count
        )

        let fastestLap = detail.splits.first(where: \.isFastest) ?? detail.splits.min(by: { $0.paceText < $1.paceText })
        let avgPowerText: String? = {
            let pattern = #"(\d+)\s*W"#
            if let r = detail.chartSummaryText.range(of: pattern, options: .regularExpression) {
                return String(detail.chartSummaryText[r])
            }
            if !detail.powerSeries.isEmpty {
                let avg = Int((detail.powerSeries.reduce(0, +) / Double(detail.powerSeries.count)).rounded())
                if avg > 0 { return "\(avg) W" }
            }
            return nil
        }()
        let avgHRText: String? = {
            let pattern = #"(\d+)\s*bpm"#
            if let r = detail.chartSummaryText.range(of: pattern, options: .regularExpression) {
                return String(detail.chartSummaryText[r])
            }
            if !detail.hrSeries.isEmpty {
                let avg = Int((detail.hrSeries.reduce(0, +) / Double(detail.hrSeries.count)).rounded())
                if avg > 0 { return "\(avg) bpm" }
            }
            return nil
        }()
        let cadenceShort: String? = {
            let pattern = #"(\d+)\s*(?:spm|rpm)"#
            if let r = detail.cadenceStrideText.range(of: pattern, options: .regularExpression) {
                return String(detail.cadenceStrideText[r])
            }
            return nil
        }()

        let hrSegments: [PosterBreakdownSegment] = detail.hrZones.map { z in
            PosterBreakdownSegment(id: z.id, fraction: z.fraction, accentRole: z.accentRole)
        }
        let highZoneSeconds = detail.hrZones
            .filter { $0.zoneLabel == "Z3" || $0.zoneLabel == "Z4" || $0.zoneLabel == "Z5" }
            .reduce(0) { $0 + $1.seconds }
        let linkedShoeFooter: String? = {
            let g = detail.gearSummaryText
            if !g.isEmpty, !g.contains("点击绑定"), !g.lowercased().contains("tap to link") {
                return "👟 \(g)"
            }
            return nil
        }()

        let teProgress = min(0.95, max(0.45, (detail.aerobicTEScore + detail.anaerobicTEScore * 0.45) / 5.2))

        switch domain {
        case .outdoorRun:
            let fourthLbl = avgPowerText != nil ? tr("功率 / 爬升", "Power / Elev") : tr("消耗 / 爬升", "Burn / Elev")
            let fourthVal = avgPowerText != nil
                ? "\(avgPowerText!) · +\(detail.elevationGainText)"
                : "\(detail.caloriesText) · +\(detail.elevationGainText)"
            let bestSplitNote = fastestLap.map { tr("最快圈 #\($0.lapIndex) \($0.paceText)", "Best Lap #\($0.lapIndex) \($0.paceText)") }
            return ActivityPosterData(
                domain: .outdoorRun,
                userName: tl(snapshot.userFullName),
                deviceCode: snapshot.deviceModelCode,
                title: tl(detail.title),
                subtitle: tl(detail.subtitle),
                benefitBadge: tl(detail.primaryBenefitText),
                metaLineText: detail.weather?.summaryLine ?? tr(String(format: "有氧 TE %.1f · 无氧 TE %.1f", detail.aerobicTEScore, detail.anaerobicTEScore), String(format: "Aer TE %.1f · Anaer TE %.1f", detail.aerobicTEScore, detail.anaerobicTEScore)),
                primaryLabel: tr("总距离", "Distance"),
                primaryValue: detail.distanceText,
                secondLabel: tr("移动用时", "Moving Time"),
                secondValue: detail.movingDurationText,
                thirdLabel: tr("平均配速", "Avg Pace"),
                thirdValue: detail.avgPaceText,
                fourthLabel: fourthLbl,
                fourthValue: fourthVal,
                routePoints: detail.routePoints,
                primarySeries: detail.hrSeries,
                secondarySeries: detail.powerSeries.isEmpty ? detail.paceSpeedSeries : detail.powerSeries,
                breakdownTitle: tr("心率五区间分布", "Heart Rate Zones"),
                breakdownTrailingText: bestSplitNote ?? avgHRText,
                breakdownSegments: hrSegments,
                tachometerCenterSubtext: "\(tr("配速", "Pace")) \(detail.avgPaceText) · \(detail.movingDurationText)",
                tachometerProgress: teProgress,
                footerNoteText: linkedShoeFooter ?? "CarbonTrack · GPS \(region.domainSuffix.capitalized) Telemetry",
                regionHost: region.domainSuffix.uppercased()
            )

        case .indoorRun:
            // Treadmill / Indoor Run: no useless `0 m` elevation! Highlight Cadence + Power (or Fastest Lap + Calories)
            let fourthLbl: String
            let fourthVal: String
            if let cadenceShort, let avgPowerText {
                fourthLbl = tr("步频 / 功率", "Cadence / Power")
                fourthVal = "\(cadenceShort) · \(avgPowerText)"
            } else if let cadenceShort {
                fourthLbl = tr("平均步频 / 消耗", "Cadence / Burn")
                fourthVal = "\(cadenceShort) · \(detail.caloriesText)"
            } else if let avgPowerText {
                fourthLbl = tr("腕部功率 / 消耗", "Power / Burn")
                fourthVal = "\(avgPowerText) · \(detail.caloriesText)"
            } else {
                fourthLbl = tr("活跃消耗 / 峰值", "Burn / Max HR")
                fourthVal = "\(detail.caloriesText) · \(detail.maxHRText)"
            }
            let overlaySec = !detail.powerSeries.isEmpty ? detail.powerSeries : detail.paceSpeedSeries
            let bestLapBadge = fastestLap.map { tr("最快圈 \($0.paceText)", "Best \($0.paceText)") }
            return ActivityPosterData(
                domain: .indoorRun,
                userName: tl(snapshot.userFullName),
                deviceCode: snapshot.deviceModelCode,
                title: tl(detail.title),
                subtitle: tl(detail.subtitle),
                benefitBadge: tl(detail.primaryBenefitText),
                metaLineText: tr(String(format: "有氧 TE %.1f · 无氧 TE %.1f · %@", detail.aerobicTEScore, detail.anaerobicTEScore, detail.caloriesText), String(format: "Aer TE %.1f · Anaer TE %.1f · %@", detail.aerobicTEScore, detail.anaerobicTEScore, detail.caloriesText)),
                primaryLabel: tr("跑步距离", "Distance"),
                primaryValue: detail.distanceText,
                secondLabel: tr("训练用时", "Duration"),
                secondValue: detail.movingDurationText,
                thirdLabel: tr("平均配速", "Avg Pace"),
                thirdValue: detail.avgPaceText,
                fourthLabel: fourthLbl,
                fourthValue: fourthVal,
                primarySeries: detail.hrSeries,
                secondarySeries: overlaySec,
                wellTopLeftBadge: !detail.powerSeries.isEmpty ? tr("● 心率 × 腕部功率", "● HR × Power") : tr("● 心率 × 配速曲线", "● HR × Speed"),
                wellTopRightBadge: bestLapBadge ?? avgPowerText,
                breakdownTitle: tr("心率区间分布", "Heart Rate Zones"),
                breakdownTrailingText: avgHRText.map { tr("均心率 \($0)", "Avg \($0)") },
                breakdownSegments: hrSegments,
                tachometerCenterSubtext: "\(detail.avgPaceText) · \(detail.movingDurationText)",
                tachometerProgress: teProgress,
                footerNoteText: linkedShoeFooter ?? tr("CarbonTrack · 室内跑步机双通道遥测", "CarbonTrack · Indoor Run Telemetry"),
                regionHost: region.domainSuffix.uppercased()
            )

        case .cycling:
            let fourthLbl = avgPowerText != nil ? tr("平均功率 / 爬升", "Power / Elev") : tr("热量 / 爬升", "Burn / Elev")
            let fourthVal = avgPowerText != nil
                ? "\(avgPowerText!) · +\(detail.elevationGainText)"
                : "\(detail.caloriesText) · +\(detail.elevationGainText)"
            return ActivityPosterData(
                domain: .cycling,
                userName: tl(snapshot.userFullName),
                deviceCode: snapshot.deviceModelCode,
                title: tl(detail.title),
                subtitle: tl(detail.subtitle),
                benefitBadge: tl(detail.primaryBenefitText),
                metaLineText: detail.weather?.summaryLine ?? tr(String(format: "有氧 TE %.1f · %@", detail.aerobicTEScore, detail.caloriesText), String(format: "Aer TE %.1f · %@", detail.aerobicTEScore, detail.caloriesText)),
                primaryLabel: tr("骑行距离", "Distance"),
                primaryValue: detail.distanceText,
                secondLabel: tr("移动用时", "Moving Time"),
                secondValue: detail.movingDurationText,
                thirdLabel: tr("平均时速", "Avg Speed"),
                thirdValue: detail.avgPaceText,
                fourthLabel: fourthLbl,
                fourthValue: fourthVal,
                routePoints: detail.routePoints,
                primarySeries: detail.hrSeries,
                secondarySeries: detail.powerSeries.isEmpty ? detail.paceSpeedSeries : detail.powerSeries,
                wellTopLeftBadge: tr("● 心率 × 速度/功率", "● HR × Output"),
                wellTopRightBadge: avgPowerText ?? detail.maxHRText,
                breakdownTitle: tr("心率与输出区间", "Heart Rate Zones"),
                breakdownTrailingText: cadenceShort,
                breakdownSegments: hrSegments,
                tachometerCenterSubtext: "\(detail.avgPaceText) · \(detail.movingDurationText)",
                tachometerProgress: teProgress,
                footerNoteText: linkedShoeFooter ?? tr("CarbonTrack · 骑行功率与路线遥测", "CarbonTrack · Cycling Telemetry"),
                regionHost: region.domainSuffix.uppercased()
            )

        case .cardioAndSport:
            // Stair Stepper, HIIT, Tennis, Badminton, Elliptical, Rowing:
            // Prioritize Active Burn, Session Duration, Court Distance (or TE if stationary 0 km), and Avg/Peak HR!
            let distNumeric = Double(
                detail.distanceText
                    .replacingOccurrences(of: "km", with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: .whitespaces)
            ) ?? 0
            let hasMeaningfulDist = detail.distanceText.lowercased().contains("km") && distNumeric >= 0.25
            let thirdLbl = hasMeaningfulDist ? tr("移动距离", "Court Distance") : tr("有氧 / 无氧 TE", "Aerobic / Anaer")
            let thirdVal = hasMeaningfulDist
                ? detail.distanceText
                : String(format: "%.1f / %.1f", detail.aerobicTEScore, detail.anaerobicTEScore)

            let hrPairText: String = {
                if let avg = avgHRText, !detail.maxHRText.hasPrefix("--") {
                    let avgNum = avg.replacingOccurrences(of: " bpm", with: "")
                    return "\(avgNum) / \(detail.maxHRText)"
                }
                return !detail.maxHRText.hasPrefix("--") ? detail.maxHRText : (avgHRText ?? "--")
            }()
            let cardioBadge: String = if detail.aerobicTEScore >= 0.8 {
                String(format: "%@ · TE %.1f", tl(detail.primaryBenefitText), detail.aerobicTEScore)
            } else {
                tr("燃脂训练 · \(detail.caloriesText)", "Active Burn · \(detail.caloriesText)")
            }
            let highZoneNote = highZoneSeconds >= 60
                ? tr("Z3–Z5 燃脂 \(GarminFormatter.mmss(seconds: highZoneSeconds))", "Z3–Z5 \(GarminFormatter.mmss(seconds: highZoneSeconds))")
                : avgHRText

            return ActivityPosterData(
                domain: .cardioAndSport,
                userName: tl(snapshot.userFullName),
                deviceCode: snapshot.deviceModelCode,
                title: tl(detail.title),
                subtitle: tl(detail.subtitle),
                benefitBadge: cardioBadge,
                metaLineText: detail.weather?.summaryLine ?? tr(String(format: "有氧 TE %.1f · 无氧 TE %.1f", detail.aerobicTEScore, detail.anaerobicTEScore), String(format: "Aer TE %.1f · Anaer TE %.1f", detail.aerobicTEScore, detail.anaerobicTEScore)),
                primaryLabel: tr("活跃燃脂消耗", "Active Calories"),
                primaryValue: detail.caloriesText,
                secondLabel: tr("训练用时", "Duration"),
                secondValue: detail.movingDurationText,
                thirdLabel: thirdLbl,
                thirdValue: thirdVal,
                fourthLabel: tr("平均 / 峰值心率", "Avg / Peak HR"),
                fourthValue: hrPairText,
                routePoints: detail.routePoints,
                primarySeries: detail.hrSeries,
                secondarySeries: detail.powerSeries,
                wellTopLeftBadge: tr("● 运动心率强度曲线", "● Cardio HR Intensity"),
                wellTopRightBadge: !detail.maxHRText.hasPrefix("--") ? tr("峰值 \(detail.maxHRText)", "Peak \(detail.maxHRText)") : nil,
                breakdownTitle: tr("燃脂与无氧心率区间", "Cardio & Anaerobic Zones"),
                breakdownTrailingText: highZoneNote,
                breakdownSegments: hrSegments,
                tachometerCenterSubtext: "\(tr("用时", "Time")) \(detail.movingDurationText) · \(hrPairText)",
                tachometerProgress: teProgress,
                footerNoteText: tr("CarbonTrack · 运动强度与能耗遥测", "CarbonTrack · Cardio & Sport Telemetry"),
                regionHost: region.domainSuffix.uppercased()
            )

        case .strength:
            // Handled via `fromStrength`, safe fallback
            return ActivityPosterData(
                domain: .strength,
                userName: tl(snapshot.userFullName),
                deviceCode: snapshot.deviceModelCode,
                title: tl(detail.title),
                subtitle: tl(detail.subtitle),
                benefitBadge: tr("肌力抗阻", "Strength"),
                metaLineText: detail.caloriesText,
                primaryLabel: tr("训练用时", "Duration"),
                primaryValue: detail.movingDurationText,
                secondLabel: tr("活跃消耗", "Calories"),
                secondValue: detail.caloriesText,
                thirdLabel: tr("有氧 TE", "Aerobic TE"),
                thirdValue: String(format: "%.1f", detail.aerobicTEScore),
                fourthLabel: tr("无氧 TE", "Anaerobic TE"),
                fourthValue: String(format: "%.1f", detail.anaerobicTEScore),
                breakdownTitle: tr("训练强度分布", "Intensity Split"),
                tachometerCenterSubtext: detail.movingDurationText,
                footerNoteText: "CarbonTrack · Strength Telemetry",
                regionHost: region.domainSuffix.uppercased()
            )
        }
    }

    private static func shortMuscleTag(_ group: MuscleGroupKind) -> String {
        switch group {
        case .chest: tr("胸", "Chest")
        case .shoulders: tr("肩", "Shoulders")
        case .back: tr("背", "Back")
        case .lowerBack: tr("下背", "Lower Back")
        case .biceps: tr("二头", "Biceps")
        case .triceps: tr("三头", "Triceps")
        case .forearms: tr("前臂", "Forearms")
        case .core: tr("核心", "Core")
        case .glutes: tr("臀", "Glutes")
        case .quads: tr("股四", "Quads")
        case .hamstrings: tr("腘绳", "Hamstrings")
        case .calves: tr("小腿", "Calves")
        }
    }
}

// MARK: - 5. Workout Poster Studio Sheet

struct ActivityPosterShareSheet: View {
    private struct SharedPosterImageItem: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    let poster: ActivityPosterData
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedStyle: PosterLayoutStyle = .telemetryCard
    @State private var selectedTheme: PosterColorTheme = .racingCarbon
    @State private var hasInitializedTheme = false
    @State private var renderedImage: UIImage? = nil
    @State private var mapSnapshots: [String: UIImage] = [:]
    @State private var isSavingToPhotos = false
    @State private var savedSuccessBanner: Bool = false
    @State private var saveErrorMessage: String? = nil
    @State private var activeShareItem: SharedPosterImageItem? = nil
    @State private var sheetSize: CGSize = CGSize(width: 393, height: 800)

    @Namespace private var styleNS

    private var usesSideBySidePosterStudio: Bool {
        sheetSize.width >= 560 || (sheetSize.width > sheetSize.height && sheetSize.width >= 480)
    }

    var body: some View {
        NavigationStack {
            Group {
                if usesSideBySidePosterStudio {
                    HStack(alignment: .center, spacing: 20) {
                        posterPreviewCanvas
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                        ScrollView(showsIndicators: false) {
                            posterControlDeck
                                .padding(.vertical, 4)
                        }
                        .frame(maxWidth: 320)
                    }
                } else {
                    VStack(spacing: 10) {
                        posterPreviewCanvas
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                            .padding(.horizontal, 4)

                        posterControlDeck
                            .layoutPriority(1)
                    }
                }
            }
            .padding(.horizontal, usesSideBySidePosterStudio ? 24 : CarbonTheme.Spacing.pageMargin)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                if newSize.width > 0, newSize.height > 0 {
                    sheetSize = newSize
                }
            }
            .navigationTitle(tr("生成运动海报", "Workout Poster"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if renderedImage == nil { renderHighResPoster() }
                        if let renderedImage {
                            activeShareItem = SharedPosterImageItem(image: renderedImage)
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    .accessibilityLabel(tr("更多系统分享", "More Share Options"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("完成", "Done")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
            .onAppear {
                if !hasInitializedTheme {
                    hasInitializedTheme = true
                    selectedTheme = (colorScheme == .light) ? .ceramicWhite : .racingCarbon
                }
                renderHighResPoster()
            }
            .task(id: "\(selectedTheme.rawValue)-\(poster.routePoints.count)") {
                await loadMapSnapshotIfNeeded(for: selectedTheme)
            }
            .sheet(item: $activeShareItem) { shareItem in
                SystemActivityShareView(items: [shareItem.image])
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var posterPreviewCanvas: some View {
        ZStack {
            if let renderedImage {
                Image(uiImage: renderedImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(selectedTheme.palette.primary.opacity(0.45), lineWidth: 1.1)
                    }
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.50 : 0.14),
                        radius: 14,
                        y: 6
                    )
                    .id("\(selectedStyle.rawValue)-\(selectedTheme.rawValue)-\(poster.domain.rawValue)")
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(CarbonTheme.surfaceContainer)
                    .aspectRatio(0.72, contentMode: .fit)
                    .overlay {
                        ProgressView()
                            .tint(CarbonTheme.primary)
                    }
            }
        }
    }

    private var posterControlDeck: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tr("海报排版样式", "Poster Layout"))
                        .font(CarbonTheme.Typography.labelSm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: poster.domain.modeIcon)
                            .font(.system(size: 10, weight: .bold))
                        Text(poster.domain.modeBadgeText)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(CarbonTheme.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(CarbonTheme.secondary.opacity(0.14), in: Capsule())
                }

                HStack(spacing: 6) {
                    ForEach(PosterLayoutStyle.allCases) { style in
                        let active = selectedStyle == style
                        Button {
                            guard selectedStyle != style else { return }
                            CarbonHaptics.selection()
                            savedSuccessBanner = false
                            withAnimation(CarbonTheme.Motion.stateChange) {
                                selectedStyle = style
                            }
                            renderHighResPoster()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: style.sfSymbol)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(style.localizedTitle(for: poster.domain))
                                    .font(CarbonTheme.Typography.labelSm)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background {
                                if active {
                                    Capsule()
                                        .fill(CarbonTheme.primary)
                                        .matchedGeometryEffect(id: "posterStylePill", in: styleNS)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3.5)
                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("海报主题配色", "Color Theme"))
                    .font(CarbonTheme.Typography.labelSm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PosterColorTheme.allCases) { theme in
                            let active = selectedTheme == theme
                            let pal = theme.palette
                            Button {
                                guard selectedTheme != theme else { return }
                                CarbonHaptics.selection()
                                savedSuccessBanner = false
                                withAnimation(CarbonTheme.Motion.stateChange) {
                                    selectedTheme = theme
                                }
                                renderHighResPoster()
                            } label: {
                                HStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(pal.canvas)
                                            .frame(width: 16, height: 16)
                                            .overlay {
                                                Circle().strokeBorder(pal.border, lineWidth: 1)
                                            }
                                        Circle()
                                            .fill(pal.primary)
                                            .frame(width: 7, height: 7)
                                    }
                                    Text(theme.title)
                                        .font(CarbonTheme.Typography.labelSm)
                                        .foregroundStyle(active ? CarbonTheme.onSurface : CarbonTheme.onSurfaceVariant)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7.5)
                                .background(
                                    active ? CarbonTheme.surfaceContainerHigh : CarbonTheme.surfaceContainer,
                                    in: Capsule()
                                )
                                .overlay {
                                    Capsule()
                                        .strokeBorder(
                                            active ? CarbonTheme.primary : CarbonTheme.outlineVariant,
                                            lineWidth: active ? 1.5 : 1
                                        )
                                }
                            }
                            .buttonStyle(CarbonPressableStyle())
                        }
                    }
                }
            }

            if let saveErrorMessage {
                Text(saveErrorMessage)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.error)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                Task { await saveRenderedPosterToPhotoAlbum() }
            } label: {
                HStack(spacing: 8) {
                    if isSavingToPhotos {
                        ProgressView()
                            .controlSize(.small)
                            .tint(CarbonTheme.onPrimary)
                    } else {
                        Image(systemName: savedSuccessBanner ? "checkmark.circle.fill" : "photo.badge.arrow.down.fill")
                            .font(.system(size: 16, weight: .bold))
                    }
                    Text(savedSuccessBanner ? tr("已保存到手机相册", "Saved to Photos") : tr("保存到手机相册", "Save to Photos"))
                        .font(CarbonTheme.Typography.labelLg)
                }
                .foregroundStyle(savedSuccessBanner ? CarbonTheme.onSecondary : CarbonTheme.onPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    savedSuccessBanner ? CarbonTheme.secondary : CarbonTheme.primary,
                    in: Capsule()
                )
            }
            .buttonStyle(CarbonPressableStyle())
            .disabled(isSavingToPhotos)
            .padding(.top, 2)
        }
    }

    private func mapSnapshotCacheKey(for theme: PosterColorTheme) -> String {
        "\(theme.rawValue)-\(theme.palette.isDarkSurface ? "dark" : "light")"
    }

    private func renderHighResPoster() {
        let mapImg = mapSnapshots[mapSnapshotCacheKey(for: selectedTheme)]
        let card = CarbonPosterCardView(
            poster: poster,
            style: selectedStyle,
            theme: selectedTheme,
            mapSnapshotImage: mapImg
        )
        .frame(width: 360)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        renderer.isOpaque = true
        withAnimation(CarbonTheme.Motion.stateChange) {
            renderedImage = renderer.uiImage
        }
    }

    private func loadMapSnapshotIfNeeded(for theme: PosterColorTheme) async {
        guard poster.domain != .strength, poster.routePoints.count >= 3 else { return }
        let key = mapSnapshotCacheKey(for: theme)
        if mapSnapshots[key] != nil {
            renderHighResPoster()
            return
        }

        let pal = theme.palette
        let snapshotImage = await Self.renderRouteMapSnapshot(
            routePoints: poster.routePoints,
            isDarkSurface: pal.isDarkSurface,
            primaryColor: UIColor(pal.primary),
            secondaryColor: UIColor(pal.secondary),
            tertiaryColor: UIColor(pal.tertiary)
        )
        guard !Task.isCancelled, let snapshotImage else { return }
        mapSnapshots[key] = snapshotImage
        if selectedTheme == theme {
            renderHighResPoster()
        }
    }

    private static func renderRouteMapSnapshot(
        routePoints: [ActivityRoutePoint],
        isDarkSurface: Bool,
        primaryColor: UIColor,
        secondaryColor: UIColor,
        tertiaryColor: UIColor
    ) async -> UIImage? {
        let lats = routePoints.map(\.latitude)
        let lons = routePoints.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max()
        else { return nil }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) * 0.5,
            longitude: (minLon + maxLon) * 0.5
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.004, (maxLat - minLat) * 1.48),
            longitudeDelta: max(0.004, (maxLon - minLon) * 1.48)
        )

        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, span: span)
        options.size = CGSize(width: 320, height: 158)
        options.scale = 3.0
        options.mapType = .standard
        options.showsBuildings = true
        options.pointOfInterestFilter = .excludingAll
        options.traitCollection = UITraitCollection(
            userInterfaceStyle: isDarkSurface ? .dark : .light
        )

        let snapshotter = MKMapSnapshotter(options: options)
        guard let snapshot = try? await snapshotter.start() else {
            return nil
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = options.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: options.size, format: format)

        return renderer.image { ctx in
            snapshot.image.draw(at: .zero)
            let cg = ctx.cgContext

            let veilColor = isDarkSurface
                ? UIColor.black.withAlphaComponent(0.18)
                : UIColor.white.withAlphaComponent(0.08)
            cg.setFillColor(veilColor.cgColor)
            cg.fill(CGRect(origin: .zero, size: options.size))

            let projected = routePoints.map { snapshot.point(for: $0.coordinate) }
            guard projected.count >= 2 else { return }

            cg.saveGState()
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setLineWidth(8.5)
            cg.setStrokeColor(primaryColor.withAlphaComponent(0.32).cgColor)
            cg.beginPath()
            cg.move(to: projected[0])
            for pt in projected.dropFirst() {
                cg.addLine(to: pt)
            }
            cg.strokePath()
            cg.restoreGState()

            let speeds = routePoints.compactMap(\.speedMetersPerSecond)
            let minSpd = speeds.min() ?? 0
            let maxSpd = speeds.max() ?? 1
            let spdSpan = max(0.001, maxSpd - minSpd)

            cg.saveGState()
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setLineWidth(3.8)

            for idx in 0..<(projected.count - 1) {
                let norm: Double
                if let spd = routePoints[idx].speedMetersPerSecond, !speeds.isEmpty {
                    norm = min(1.0, max(0.0, (spd - minSpd) / spdSpan))
                } else {
                    norm = Double(idx) / Double(max(1, projected.count - 1))
                }
                let segColor: UIColor = if norm < 0.36 {
                    secondaryColor
                } else if norm < 0.70 {
                    tertiaryColor
                } else {
                    primaryColor
                }
                cg.setStrokeColor(segColor.cgColor)
                cg.beginPath()
                cg.move(to: projected[idx])
                cg.addLine(to: projected[idx + 1])
                cg.strokePath()
            }
            cg.restoreGState()

            if let startPt = projected.first {
                let halo = CGRect(x: startPt.x - 7, y: startPt.y - 7, width: 14, height: 14)
                cg.setFillColor(secondaryColor.withAlphaComponent(0.32).cgColor)
                cg.fillEllipse(in: halo)
                let dot = CGRect(x: startPt.x - 4.2, y: startPt.y - 4.2, width: 8.4, height: 8.4)
                cg.setFillColor(secondaryColor.cgColor)
                cg.fillEllipse(in: dot)
                cg.setStrokeColor(UIColor.white.cgColor)
                cg.setLineWidth(1.5)
                cg.strokeEllipse(in: dot)
            }

            if let endPt = projected.last {
                let halo = CGRect(x: endPt.x - 8, y: endPt.y - 8, width: 16, height: 16)
                cg.setFillColor(primaryColor.withAlphaComponent(0.34).cgColor)
                cg.fillEllipse(in: halo)
                let dot = CGRect(x: endPt.x - 4.8, y: endPt.y - 4.8, width: 9.6, height: 9.6)
                cg.setFillColor(primaryColor.cgColor)
                cg.fillEllipse(in: dot)
                cg.setStrokeColor(UIColor.white.cgColor)
                cg.setLineWidth(1.6)
                cg.strokeEllipse(in: dot)
            }
        }
    }

    private func saveRenderedPosterToPhotoAlbum() async {
        saveErrorMessage = nil
        if renderedImage == nil {
            renderHighResPoster()
        }
        guard let imageToSave = renderedImage else { return }

        isSavingToPhotos = true
        defer { isSavingToPhotos = false }

        let authStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard authStatus == .authorized || authStatus == .limited else {
            saveErrorMessage = tr(
                "未获得相册写入权限，请在 iPhone「设置 → 隐私与安全性 → 照片」中允许 CarbonTrack 添加照片。",
                "Photo access denied. Enable Photos access for CarbonTrack in iOS Settings → Privacy & Security → Photos."
            )
            return
        }

        let pngBytes = imageToSave.pngData()
        do {
            try await Self.persistPosterToPhotoLibrary(
                pngData: pngBytes,
                fallbackImage: imageToSave
            )
            CarbonHaptics.success()
            withAnimation(CarbonTheme.Motion.stateChange) {
                savedSuccessBanner = true
            }
        } catch {
            saveErrorMessage = tr("保存到相册失败：\(error.localizedDescription)", "Failed to save to Photos: \(error.localizedDescription)")
        }
    }

    private nonisolated static func persistPosterToPhotoLibrary(
        pngData: Data?,
        fallbackImage: UIImage
    ) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            if let pngData {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: pngData, options: nil)
            } else {
                PHAssetChangeRequest.creationRequestForAsset(from: fallbackImage)
            }
        }
    }
}

// MARK: - 6. Domain-Adaptive Multi-Style Poster Card Renderer (`360pt` × `3x` Retina)

private struct CarbonPosterCardView: View {
    let poster: ActivityPosterData
    let style: PosterLayoutStyle
    let theme: PosterColorTheme
    var mapSnapshotImage: UIImage? = nil

    private var pal: PosterColorTheme.Palette { theme.palette }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch style {
            case .telemetryCard:
                telemetryCardBody
            case .editorialHero:
                editorialHeroBody
            case .superbikeHUD:
                superbikeHUDBody
            }
        }
        .padding(20)
        .background {
            ZStack {
                pal.canvas
                PosterDiagonalWeaveCanvas(isDarkSurface: pal.isDarkSurface)
            }
        }
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [pal.primary, pal.secondary.opacity(0.85)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 3.5)
        }
    }

    // MARK: Style 1 — `赛道仪表` / `肌群热力`

    private var telemetryCardBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            posterBrandHeader

            VStack(alignment: .leading, spacing: 3.5) {
                HStack(alignment: .center) {
                    Text(poster.title)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(pal.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .layoutPriority(1)
                    Spacer(minLength: 6)
                    Text(poster.benefitBadge)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(pal.onPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(pal.primary, in: Capsule())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Text(poster.subtitle)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(pal.textMuted)
                    .lineLimit(1)
                if let meta = poster.metaLineText, !meta.isEmpty {
                    Text(meta)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(pal.tertiary)
                        .lineLimit(1)
                }
            }

            heroVisualWell(height: poster.domain == .strength ? 164 : 156, isEditorial: false)

            HStack(spacing: 10) {
                posterStatPod(label: poster.primaryLabel, value: poster.primaryValue, accent: pal.primary)
                posterStatPod(label: poster.secondLabel, value: poster.secondValue, accent: pal.textPrimary)
            }
            HStack(spacing: 10) {
                posterStatPod(label: poster.thirdLabel, value: poster.thirdValue, accent: pal.secondary)
                posterStatPod(label: poster.fourthLabel, value: poster.fourthValue, accent: poster.domain == .strength ? pal.tertiary : pal.hr)
            }

            if !poster.breakdownSegments.isEmpty {
                posterBreakdownSection
            }

            posterBrandFooter
        }
    }

    // MARK: Style 2 — `杂志大片` (Domain-Tailored Editorial Cover)

    private var editorialHeroBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            posterBrandHeader

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(poster.primaryLabel.uppercased())
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(pal.primary)
                    Text("·")
                        .foregroundStyle(pal.textMuted)
                    Text(poster.benefitBadge)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(pal.secondary)
                        .lineLimit(1)
                }

                Text(poster.primaryValue)
                    .font(Font(UIFont.monospacedSystemFont(ofSize: 42, weight: .heavy)))
                    .foregroundStyle(pal.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)

                Text("\(poster.title)  ·  \(poster.subtitle)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(pal.textMuted)
                    .lineLimit(1)
            }

            heroVisualWell(height: poster.domain == .strength ? 148 : 134, isEditorial: true)

            Rectangle()
                .fill(pal.border)
                .frame(height: 1)

            HStack(alignment: .top, spacing: 12) {
                editorialColumn(label: poster.secondLabel, value: poster.secondValue, tint: pal.textPrimary)
                editorialColumn(label: poster.thirdLabel, value: poster.thirdValue, tint: pal.secondary)
                editorialColumn(
                    label: poster.fourthLabel.components(separatedBy: "/").first?.trimmingCharacters(in: .whitespaces) ?? poster.fourthLabel,
                    value: poster.fourthValue.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespaces) ?? poster.fourthValue,
                    tint: pal.primary
                )
            }

            posterBrandFooter
        }
    }

    // MARK: Style 3 — `机车转速盘` / `容量表盘`

    private var superbikeHUDBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            posterBrandHeader

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(poster.title)
                        .font(.system(size: 19.5, weight: .bold))
                        .foregroundStyle(pal.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Text(poster.subtitle)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(pal.textMuted)
                        .lineLimit(1)
                }
                .layoutPriority(1)
                Spacer(minLength: 6)
                Text(poster.benefitBadge)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(pal.onPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(pal.primary, in: Capsule())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            ZStack {
                pal.well
                PosterDiagonalWeaveCanvas(isDarkSurface: pal.isDarkSurface)

                PosterTachometerHUDCanvas(palette: pal, sweepFraction: poster.tachometerProgress)
                    .frame(width: 196, height: 196)

                VStack(spacing: 3) {
                    Text(poster.primaryLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(pal.textMuted)
                    Text(poster.primaryValue)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 25, weight: .heavy)))
                        .foregroundStyle(pal.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                        .frame(maxWidth: 138)
                    Text(poster.tachometerCenterSubtext)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 10.5, weight: .bold)))
                        .foregroundStyle(pal.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: 152)
                }
                .offset(y: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 206)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(pal.border, lineWidth: 1)
            }

            HStack(spacing: 10) {
                if poster.domain == .strength {
                    posterStatPod(label: poster.fourthLabel, value: poster.fourthValue, accent: pal.secondary)
                    posterStatPod(
                        label: poster.strengthHighlights.first?.title ?? poster.secondLabel,
                        value: poster.strengthHighlights.first?.primaryMetric ?? poster.secondValue,
                        accent: pal.tertiary
                    )
                } else {
                    posterStatPod(label: poster.thirdLabel, value: poster.thirdValue, accent: pal.secondary)
                    posterStatPod(label: poster.fourthLabel, value: poster.fourthValue, accent: pal.tertiary)
                }
            }

            if poster.domain == .strength, !poster.breakdownSegments.isEmpty {
                posterBreakdownSection
            }

            posterBrandFooter
        }
    }

    // MARK: - Domain-Adaptive Visual Well (Strength Muscle Heatmap vs GPS Map vs Dual Telemetry)

    @ViewBuilder
    private func heroVisualWell(height: CGFloat, isEditorial: Bool) -> some View {
        ZStack {
            if poster.domain == .strength {
                pal.well
                PosterDiagonalWeaveCanvas(isDarkSurface: pal.isDarkSurface)
                PosterStrengthHeroStage(
                    activations: poster.muscleActivations,
                    highlightsHeader: poster.strengthHighlightsHeader,
                    highlights: poster.strengthHighlights,
                    palette: pal,
                    musclePalette: theme.anatomicalMusclePalette
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            } else if let mapSnapshotImage, poster.routePoints.count >= 3 {
                Image(uiImage: mapSnapshotImage)
                    .resizable()
                    .scaledToFill()
            } else if poster.routePoints.count >= 3 {
                pal.well
                PosterDiagonalWeaveCanvas(isDarkSurface: pal.isDarkSurface)
                PosterRouteVectorCanvas(routePoints: poster.routePoints, palette: pal)
                    .padding(14)
            } else {
                pal.well
                PosterDiagonalWeaveCanvas(isDarkSurface: pal.isDarkSurface)
                PosterDualTelemetryCanvas(
                    primaryValues: poster.primarySeries,
                    secondaryValues: poster.secondarySeries,
                    palette: pal
                )
                .padding(.horizontal, 12)
                .padding(.top, 24)
                .padding(.bottom, 10)

                VStack {
                    HStack {
                        if let leftTag = poster.wellTopLeftBadge {
                            Text(leftTag)
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(pal.textMuted)
                        }
                        Spacer()
                        if let rightTag = poster.wellTopRightBadge {
                            Text(rightTag)
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(pal.secondary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(pal.pod.opacity(0.92), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.top, 8)
                    Spacer()
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: isEditorial ? 12 : 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: isEditorial ? 12 : 14, style: .continuous)
                .strokeBorder(pal.border, lineWidth: 1)
        }
    }

    // MARK: - Shared Poster Subcomponents

    private var posterBrandHeader: some View {
        HStack(spacing: 10) {
            Image("CarbonTrackLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 35, height: 35)
                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(pal.primary.opacity(0.6), lineWidth: 0.9)
                }

            VStack(alignment: .leading, spacing: 1.5) {
                Text("CARBONTRACK")
                    .font(.system(size: 12.5, weight: .black, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(pal.textPrimary)
                Text("MOTORSPORT × FITNESS")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(pal.primary)
            }

            Spacer()

            Text("\(poster.userName) · \(poster.deviceCode)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(pal.secondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(pal.pod, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(pal.border, lineWidth: 0.8)
                }
        }
    }

    private var posterBreakdownSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(poster.breakdownTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(pal.textMuted)
                Spacer()
                if let trailing = poster.breakdownTrailingText, !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(pal.secondary)
                }
            }

            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(poster.breakdownSegments) { seg in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(segmentColor(seg.accentRole))
                            .frame(width: max(8, geo.size.width * max(0.05, seg.fraction)))
                    }
                }
            }
            .frame(height: 6.5)

            if !poster.breakdownLegendItems.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(poster.breakdownLegendItems.enumerated()), id: \.offset) { idx, item in
                        HStack(spacing: 3.5) {
                            Circle()
                                .fill(idx == 0 ? pal.primary : (idx == 1 ? pal.tertiary : pal.secondary))
                                .frame(width: 5, height: 5)
                            Text(item)
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(pal.textMuted)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private var posterBrandFooter: some View {
        HStack(spacing: 6) {
            Image("CarbonTrackLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 16, height: 16)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(poster.footerNoteText)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(pal.textMuted)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text("\(poster.regionHost) VERIFIED")
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(pal.primary)
        }
    }

    private func posterStatPod(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(pal.textMuted)
                .lineLimit(1)
            Text(value)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 18.5, weight: .bold)))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(pal.pod, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(pal.border.opacity(0.7), lineWidth: 0.8)
        }
    }

    private func editorialColumn(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(pal.textMuted)
                .lineLimit(1)
            Text(value)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 15.5, weight: .bold)))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func segmentColor(_ role: MetricAccentRole) -> Color {
        switch role {
        case .hr: pal.hr
        case .tertiary: pal.tertiary
        case .secondary: pal.secondary
        case .primary: pal.primary
        case .neutral: pal.textMuted.opacity(0.45)
        }
    }
}

// MARK: - 7. Strength Anatomical Muscle Heatmap + Top Lifts Stage (Poster-Theme Aware)

private struct PosterStrengthHeroStage: View {
    let activations: [MuscleActivationItem]
    let highlightsHeader: String
    let highlights: [StrengthLiftHighlight]
    let palette: PosterColorTheme.Palette
    let musclePalette: AnatomicalMusclePalette

    var body: some View {
        HStack(spacing: 10) {
            // Left Pane: Sculpted Multi-Head Front & Back Anatomical Muscle Heatmap
            HStack(spacing: 4) {
                VStack(spacing: 2) {
                    AnatomicalMuscleFigureView(
                        isFront: true,
                        activations: activations,
                        palette: musclePalette,
                        showCalibrationGrid: false
                    )
                    Text(tr("正面", "FRONT"))
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.textMuted)
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: 2) {
                    AnatomicalMuscleFigureView(
                        isFront: false,
                        activations: activations,
                        palette: musclePalette,
                        showCalibrationGrid: false
                    )
                    Text(tr("背面", "BACK"))
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.textMuted)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(width: 136)

            Rectangle()
                .fill(palette.border.opacity(0.8))
                .frame(width: 1)
                .padding(.vertical, 4)

            // Right Pane: Top Lifts / Resistance Load Highlights
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Circle().fill(palette.primary).frame(width: 5.5, height: 5.5)
                    Text(highlightsHeader)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.textMuted)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }

                ForEach(highlights.prefix(3)) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(item.rankText)
                                .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                                .foregroundStyle(palette.primary)
                            Text(item.title)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(item.primaryMetric)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                            Spacer(minLength: 2)
                            Text(item.subMetric)
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundStyle(palette.textMuted)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(palette.pod.opacity(0.92), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - 8. Vector Canvases (Dual Telemetry, GPS Route, Tachometer, Weave)

private struct PosterDualTelemetryCanvas: View {
    let primaryValues: [Double]
    let secondaryValues: [Double]
    let palette: PosterColorTheme.Palette

    var body: some View {
        Canvas { context, size in
            for frac in [0.2, 0.55, 0.9] {
                let y = size.height * CGFloat(frac)
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(grid, with: .color(palette.border.opacity(0.65)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
            }

            let mainVals = primaryValues.count >= 2 ? primaryValues : [126, 138, 146, 152, 158, 163, 160, 166]
            drawSeries(
                values: mainVals,
                in: size,
                stroke: palette.primary,
                fillTop: palette.primary.opacity(0.28),
                lineWidth: 2.6,
                dashed: false,
                context: &context
            )

            if secondaryValues.count >= 2 {
                drawSeries(
                    values: secondaryValues,
                    in: size,
                    stroke: palette.secondary,
                    fillTop: nil,
                    lineWidth: 1.9,
                    dashed: true,
                    context: &context
                )
            }
        }
    }

    private func drawSeries(
        values: [Double],
        in size: CGSize,
        stroke: Color,
        fillTop: Color?,
        lineWidth: CGFloat,
        dashed: Bool,
        context: inout GraphicsContext
    ) {
        let lo = values.min() ?? 0
        let hi = values.max() ?? 100
        let span = max(1, hi - lo)

        var line = Path()
        var firstPt: CGPoint = .zero
        var lastPt: CGPoint = .zero
        for (idx, v) in values.enumerated() {
            let x = size.width * CGFloat(idx) / CGFloat(max(1, values.count - 1))
            let y = size.height * (0.92 - CGFloat((v - lo) / span) * 0.78)
            let pt = CGPoint(x: x, y: y)
            if idx == 0 {
                firstPt = pt
                line.move(to: pt)
            } else {
                line.addLine(to: pt)
            }
            lastPt = pt
        }

        if let fillTop {
            var area = line
            area.addLine(to: CGPoint(x: lastPt.x, y: size.height))
            area.addLine(to: CGPoint(x: firstPt.x, y: size.height))
            area.closeSubpath()
            context.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [fillTop, .clear]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
        }

        let style = dashed
            ? StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: [4, 3])
            : StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        context.stroke(line, with: .color(stroke), style: style)
    }
}

private struct PosterDiagonalWeaveCanvas: View {
    let isDarkSurface: Bool

    var body: some View {
        let tint: Color = isDarkSurface ? .white.opacity(0.026) : .black.opacity(0.020)
        Canvas { context, size in
            let step: CGFloat = 8
            let diagonal = size.width + size.height
            var path = Path()
            var offset: CGFloat = -size.height
            while offset < diagonal {
                path.move(to: CGPoint(x: offset, y: 0))
                path.addLine(to: CGPoint(x: offset + size.height, y: size.height))
                offset += step
            }
            context.stroke(path, with: .color(tint), lineWidth: 2)
        }
    }
}

private struct PosterTachometerHUDCanvas: View {
    let palette: PosterColorTheme.Palette
    var sweepFraction: Double = 0.82

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.52)
            let radius = min(size.width, size.height) * 0.42
            let startDeg = 140.0
            let sweepDeg = 260.0
            let clamped = min(0.96, max(0.35, sweepFraction))

            var track = Path()
            track.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(startDeg),
                endAngle: .degrees(startDeg + sweepDeg),
                clockwise: false
            )
            context.stroke(track, with: .color(palette.border), style: StrokeStyle(lineWidth: 9, lineCap: .round))

            var activeArc = Path()
            activeArc.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(startDeg),
                endAngle: .degrees(startDeg + sweepDeg * clamped),
                clockwise: false
            )
            context.stroke(
                activeArc,
                with: .linearGradient(
                    Gradient(colors: [palette.secondary, palette.tertiary, palette.primary]),
                    startPoint: CGPoint(x: 0, y: size.height),
                    endPoint: CGPoint(x: size.width, y: 0)
                ),
                style: StrokeStyle(lineWidth: 9, lineCap: .round)
            )

            let tickCount = 28
            for i in 0...tickCount {
                let frac = Double(i) / Double(tickCount)
                let rad = (startDeg + sweepDeg * frac) * .pi / 180.0
                let isMajor = i % 7 == 0
                let rInner = radius - (isMajor ? 17 : 13)
                let rOuter = radius - 9
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + cos(rad) * rInner, y: center.y + sin(rad) * rInner))
                tick.addLine(to: CGPoint(x: center.x + cos(rad) * rOuter, y: center.y + sin(rad) * rOuter))
                let tickColor = frac >= 0.75 ? palette.primary : palette.textMuted.opacity(isMajor ? 0.75 : 0.38)
                context.stroke(tick, with: .color(tickColor), style: StrokeStyle(lineWidth: isMajor ? 1.8 : 1.0, lineCap: .round))
            }
        }
    }
}

private struct PosterRouteVectorCanvas: View {
    let routePoints: [ActivityRoutePoint]
    let palette: PosterColorTheme.Palette

    var body: some View {
        Canvas { context, size in
            let lats = routePoints.map(\.latitude)
            let lons = routePoints.map(\.longitude)
            guard let minLat = lats.min(), let maxLat = lats.max(),
                  let minLon = lons.min(), let maxLon = lons.max()
            else { return }

            let latSpan = max(0.0005, maxLat - minLat)
            let lonSpan = max(0.0005, maxLon - minLon)

            func mapPt(_ pt: ActivityRoutePoint) -> CGPoint {
                let xNorm = (pt.longitude - minLon) / lonSpan
                let yNorm = (pt.latitude - minLat) / latSpan
                return CGPoint(
                    x: size.width * 0.08 + CGFloat(xNorm) * size.width * 0.84,
                    y: size.height * 0.90 - CGFloat(yNorm) * size.height * 0.80
                )
            }

            var path = Path()
            for (idx, pt) in routePoints.enumerated() {
                let p = mapPt(pt)
                if idx == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }

            context.stroke(path, with: .color(palette.primary.opacity(0.26)), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
            context.stroke(
                path,
                with: .linearGradient(
                    Gradient(colors: [palette.secondary, palette.tertiary, palette.primary]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)
                ),
                style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
            )

            if let first = routePoints.first {
                let s = mapPt(first)
                context.fill(Path(ellipseIn: CGRect(x: s.x - 4, y: s.y - 4, width: 8, height: 8)), with: .color(palette.secondary))
            }
            if let last = routePoints.last {
                let e = mapPt(last)
                context.fill(Path(ellipseIn: CGRect(x: e.x - 5, y: e.y - 5, width: 10, height: 10)), with: .color(palette.primary))
            }
        }
    }
}

struct SystemActivityShareView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
