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
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "map.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text("GPS 户外轨迹地图")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(RouteColorMetric.allCases) { mode in
                        let active = colorMetric == mode
                        Button {
                            CarbonHaptics.selection()
                            withAnimation(CarbonTheme.Motion.stateChange) {
                                colorMetric = mode
                            }
                        } label: {
                            Text(mode == .pace ? "配速" : "心率")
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
                    Annotation("起点", coordinate: first.coordinate) {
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
                    Annotation("终点", coordinate: last.coordinate) {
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
                legendDot(CarbonTheme.secondary, colorMetric == .pace ? "轻松配速" : "有氧低心率")
                legendDot(CarbonTheme.tertiary, colorMetric == .pace ? "节奏巡航" : "阈值区间")
                legendDot(CarbonTheme.primary, colorMetric == .pace ? "高速冲刺" : "峰值高心率")
                Spacer()
                Text("\(routePoints.count) 轨迹点")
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
                        Text("活动名称")
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onSurface)
                        TextField("输入活动名称", text: $draftTitle)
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
                                Text("关联跑鞋 / 运动装备")
                                    .font(CarbonTheme.Typography.titleMd)
                                    .foregroundStyle(CarbonTheme.onSurface)
                                Spacer()
                                Text("同步佳明装备库")
                                    .font(CarbonTheme.Typography.bodySm)
                                    .foregroundStyle(CarbonTheme.primary)
                            }

                            if store.snapshot.gearItems.isEmpty {
                                Text("当前账号暂无已录入装备，可在底部「训练 → 装备库」新建碳板鞋或日常训练鞋。")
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
                                                Text(String(format: "%@ · 累计 %.1f / %.0f km", gear.displayName, gear.totalDistanceKm, gear.maxDistanceKm))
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
                        Text("保存并同步至佳明中国")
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
            .navigationTitle("重命名活动")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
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

// MARK: - 3. Multi-Theme × Multi-Style Workout Poster Studio (Single Image Preview + Direct Save to Photos)

enum PosterLayoutStyle: String, CaseIterable, Identifiable, Sendable {
    case telemetryCard = "赛道仪表"
    case editorialHero = "杂志大片"
    case superbikeHUD = "机车转速盘"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .telemetryCard: "rectangle.grid.2x2.fill"
        case .editorialHero: "textformat.size.larger"
        case .superbikeHUD: "gauge.with.dots.needle.67percent"
        }
    }
}

enum PosterColorTheme: String, CaseIterable, Identifiable, Sendable {
    case ducatiCarbon = "杜卡迪碳黑"
    case ceramicWhite = "赛道陶瓷白"
    case obsidianGold = "暗金黑曜"
    case emeraldNight = "极光翡翠"

    var id: String { rawValue }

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
        case .ducatiCarbon:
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
}

struct ActivityPosterData: Sendable {
    var userName: String
    var deviceCode: String
    var title: String
    var subtitle: String
    var benefitBadge: String
    var primaryLabel: String
    var primaryValue: String
    var durationLabel: String = "训练用时"
    var durationValue: String
    var thirdLabel: String
    var thirdValue: String
    var fourthLabel: String
    var fourthValue: String
    var weatherText: String?
    var gearText: String?
    var routePoints: [ActivityRoutePoint]
    var hrSeries: [Double]
    var zones: [HeartRateZoneBucket]
}

struct ActivityPosterShareSheet: View {
    private struct SharedPosterImageItem: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    let poster: ActivityPosterData
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedStyle: PosterLayoutStyle = .telemetryCard
    @State private var selectedTheme: PosterColorTheme = .ducatiCarbon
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
                    // iPhone Duo Unfolded / Landscape: Side-by-Side Poster Studio (Preview Left, Controls Right)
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
                    VStack(spacing: 12) {
                        posterPreviewCanvas
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                            .padding(.horizontal, 4)

                        posterControlDeck
                            .layoutPriority(1)
                    }
                }
            }
            .padding(.horizontal, usesSideBySidePosterStudio ? 24 : CarbonTheme.Spacing.pageMargin)
            .padding(.top, 6)
            .padding(.bottom, 12)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                if newSize.width > 0, newSize.height > 0 {
                    sheetSize = newSize
                }
            }
            .navigationTitle("生成运动海报")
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
                    .accessibilityLabel("更多系统分享")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
            .onAppear {
                if !hasInitializedTheme {
                    hasInitializedTheme = true
                    selectedTheme = (colorScheme == .light) ? .ceramicWhite : .ducatiCarbon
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
                    .id("\(selectedStyle.rawValue)-\(selectedTheme.rawValue)")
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
                Text("海报排版样式")
                    .font(CarbonTheme.Typography.labelSm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)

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
                                Text(style.rawValue)
                                    .font(CarbonTheme.Typography.labelSm)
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
                Text("海报主题配色")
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
                                    Text(theme.rawValue)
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
                    Text(savedSuccessBanner ? "已保存到手机相册" : "保存到手机相册")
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
        guard poster.routePoints.count >= 3 else { return }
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

            // Subtle contrast veil so the color-graded GPS route pops cleanly against map labels
            let veilColor = isDarkSurface
                ? UIColor.black.withAlphaComponent(0.18)
                : UIColor.white.withAlphaComponent(0.08)
            cg.setFillColor(veilColor.cgColor)
            cg.fill(CGRect(origin: .zero, size: options.size))

            let projected = routePoints.map { snapshot.point(for: $0.coordinate) }
            guard projected.count >= 2 else { return }

            // 1. Soft outer glow behind full route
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

            // 2. Pace/progress color-graded segments projected accurately onto the real map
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

            // 3. Start (emerald) & Finish (primary) markers with crisp halo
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
            saveErrorMessage = "未获得相册写入权限，请在 iPhone「设置 → 隐私与安全性 → 照片」中允许 CarbonTrack 添加照片。"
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
            saveErrorMessage = "保存到相册失败：\(error.localizedDescription)"
        }
    }

    // `PHPhotoLibrary.performChanges` invokes its change block on an internal Photos
    // background queue. Under Swift 6 + `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`,
    // defining the closure inside a `@MainActor` method causes the compiler to insert
    // a main-executor assertion (`_swift_task_reportUnexpectedExecutor`) and crash.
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

    // MARK: Style 1 — `赛道仪表` (Classic Full Motorsport Instrumentation)

    private var telemetryCardBody: some View {
        VStack(alignment: .leading, spacing: 15) {
            posterBrandHeader

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center) {
                    Text(poster.title)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(pal.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(poster.benefitBadge)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(pal.onPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(pal.primary, in: Capsule())
                }
                Text(poster.subtitle)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(pal.textMuted)
                if let weather = poster.weatherText {
                    Text(weather)
                        .font(.system(size: 11))
                        .foregroundStyle(pal.tertiary)
                }
            }

            ZStack {
                if let mapSnapshotImage, poster.routePoints.count >= 3 {
                    Image(uiImage: mapSnapshotImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    pal.well
                    PosterDiagonalWeaveCanvas(isDarkSurface: pal.isDarkSurface)

                    if poster.routePoints.count >= 3 {
                        PosterRouteVectorCanvas(routePoints: poster.routePoints, palette: pal)
                            .padding(16)
                    } else if poster.hrSeries.count >= 2 {
                        PosterWaveformCanvas(values: poster.hrSeries, palette: pal)
                            .padding(14)
                    }
                }
            }
            .frame(height: 158)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(pal.border, lineWidth: 1)
            }

            HStack(spacing: 10) {
                posterStatPod(label: poster.primaryLabel, value: poster.primaryValue, accent: pal.primary)
                posterStatPod(label: poster.durationLabel, value: poster.durationValue, accent: pal.textPrimary)
            }
            HStack(spacing: 10) {
                posterStatPod(label: poster.thirdLabel, value: poster.thirdValue, accent: pal.secondary)
                posterStatPod(label: poster.fourthLabel, value: poster.fourthValue, accent: pal.hr)
            }

            if !poster.zones.isEmpty {
                posterZonesBar
            }

            posterBrandFooter
        }
    }

    // MARK: Style 2 — `杂志大片` (Minimalist Big-Number Editorial Cover)

    private var editorialHeroBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            posterBrandHeader

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(poster.primaryLabel.uppercased())
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(pal.primary)
                    Text("·")
                        .foregroundStyle(pal.textMuted)
                    Text(poster.benefitBadge)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(pal.secondary)
                }

                Text(poster.primaryValue)
                    .font(Font(UIFont.monospacedSystemFont(ofSize: 44, weight: .heavy)))
                    .foregroundStyle(pal.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text("\(poster.title)  ·  \(poster.subtitle)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(pal.textMuted)
                    .lineLimit(1)
            }

            // Editorial Route Map / Waveform Ribbon
            ZStack {
                if let mapSnapshotImage, poster.routePoints.count >= 3 {
                    Image(uiImage: mapSnapshotImage)
                        .resizable()
                        .scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(pal.border.opacity(0.85), lineWidth: 1)
                        }
                } else if poster.routePoints.count >= 3 {
                    PosterRouteVectorCanvas(routePoints: poster.routePoints, palette: pal)
                        .padding(.vertical, 6)
                } else if poster.hrSeries.count >= 2 {
                    PosterWaveformCanvas(values: poster.hrSeries, palette: pal)
                        .padding(.vertical, 6)
                }
            }
            .frame(height: 132)

            Rectangle()
                .fill(pal.border)
                .frame(height: 1)

            HStack(alignment: .top, spacing: 12) {
                editorialColumn(label: poster.durationLabel, value: poster.durationValue, tint: pal.textPrimary)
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

    // MARK: Style 3 — `机车转速盘` (Superbike Digital Cockpit Tachometer HUD)

    private var superbikeHUDBody: some View {
        VStack(alignment: .leading, spacing: 15) {
            posterBrandHeader

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(poster.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(pal.textPrimary)
                        .lineLimit(1)
                    Text(poster.subtitle)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(pal.textMuted)
                }
                Spacer()
                Text(poster.benefitBadge)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(pal.onPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(pal.primary, in: Capsule())
            }

            // Central Superbike Radial Tachometer Ring
            ZStack {
                pal.well
                PosterDiagonalWeaveCanvas(isDarkSurface: pal.isDarkSurface)

                PosterTachometerHUDCanvas(palette: pal)
                    .frame(width: 196, height: 196)

                VStack(spacing: 3) {
                    Text(poster.primaryLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(pal.textMuted)
                    Text(poster.primaryValue)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 26, weight: .heavy)))
                        .foregroundStyle(pal.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .frame(maxWidth: 132)
                    Text("\(poster.durationLabel) \(poster.durationValue)")
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 11.5, weight: .bold)))
                        .foregroundStyle(pal.secondary)
                }
                .offset(y: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 210)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(pal.border, lineWidth: 1)
            }

            HStack(spacing: 10) {
                posterStatPod(label: poster.thirdLabel, value: poster.thirdValue, accent: pal.secondary)
                posterStatPod(label: poster.fourthLabel, value: poster.fourthValue, accent: pal.tertiary)
            }

            posterBrandFooter
        }
    }

    // MARK: - Shared Poster Subcomponents (with CarbonTrack Helmet × ECG Logo)

    private var posterBrandHeader: some View {
        HStack(spacing: 10) {
            Image("CarbonTrackLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(pal.primary.opacity(0.6), lineWidth: 0.9)
                }

            VStack(alignment: .leading, spacing: 1.5) {
                Text("CARBONTRACK")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(pal.textPrimary)
                Text("MOTORSPORT × FITNESS")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(pal.primary)
            }

            Spacer()

            Text("\(poster.userName) · \(poster.deviceCode)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(pal.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(pal.pod, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(pal.border, lineWidth: 0.8)
                }
        }
    }

    private var posterZonesBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("心率区间分布")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(pal.textMuted)
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(poster.zones) { z in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(zoneColor(z.accentRole))
                            .frame(width: max(8, geo.size.width * max(0.05, z.fraction)))
                    }
                }
            }
            .frame(height: 7)
        }
    }

    private var posterBrandFooter: some View {
        HStack(spacing: 6) {
            Image("CarbonTrackLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 17, height: 17)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(poster.gearText ?? "CarbonTrack · Garmin.cn Telemetry")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(pal.textMuted)
                .lineLimit(1)
            Spacer()
            Text("GARMIN.CN VERIFIED")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(pal.primary)
        }
    }

    private func posterStatPod(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(pal.textMuted)
            Text(value)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 20, weight: .bold)))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(pal.pod, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(pal.border.opacity(0.7), lineWidth: 0.8)
        }
    }

    private func editorialColumn(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(pal.textMuted)
            Text(value)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 16, weight: .bold)))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func zoneColor(_ role: MetricAccentRole) -> Color {
        switch role {
        case .hr: pal.hr
        case .tertiary: pal.tertiary
        case .secondary: pal.secondary
        case .primary: pal.primary
        case .neutral: pal.textMuted
        }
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

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.52)
            let radius = min(size.width, size.height) * 0.42
            let startDeg = 140.0
            let sweepDeg = 260.0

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
                endAngle: .degrees(startDeg + sweepDeg * 0.82),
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

            // Precision radial tachometer ticks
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

private struct PosterWaveformCanvas: View {
    let values: [Double]
    let palette: PosterColorTheme.Palette

    var body: some View {
        Canvas { context, size in
            let lo = values.min() ?? 0
            let hi = values.max() ?? 100
            let span = max(1, hi - lo)

            var line = Path()
            var firstPt: CGPoint = .zero
            var lastPt: CGPoint = .zero
            for (idx, v) in values.enumerated() {
                let x = size.width * CGFloat(idx) / CGFloat(max(1, values.count - 1))
                let y = size.height * (1.0 - CGFloat((v - lo) / span) * 0.82) - size.height * 0.08
                let pt = CGPoint(x: x, y: y)
                if idx == 0 {
                    firstPt = pt
                    line.move(to: pt)
                } else {
                    line.addLine(to: pt)
                }
                lastPt = pt
            }
            var area = line
            area.addLine(to: CGPoint(x: lastPt.x, y: size.height))
            area.addLine(to: CGPoint(x: firstPt.x, y: size.height))
            area.closeSubpath()

            context.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [palette.primary.opacity(0.30), .clear]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            context.stroke(line, with: .color(palette.primary), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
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
