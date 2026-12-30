import SwiftUI
import UIKit

/// スペースモードの太陽系シミュレーション。
/// ページ／タブという概念は無く、実物比の軌道を
/// 公転し続ける惑星の間を、ピンチ・ドラッグ・
/// タップ飛行でシームレスに移動する。
///
/// 実物比の内訳:
/// - 軌道半径: 地球1.0AU／火星1.52AU／木星5.2AU／
///   土星9.58AU（そのままの比）
/// - 惑星直径: 地球1／火星0.53／木星11.0／土星9.45
///   （比は実物通り。絶対サイズは、実寸だと全体表示で
///   地球が0.002ptになるため一定倍率で拡大している）
/// - 公転周期: 365日／687日／4333日／10759日
///   （比は実物通り。時間だけ地球1年=12秒に圧縮）
/// 中心は再生中アートワーク（太陽の位置。実物の
/// 太陽径だと内側の惑星を飲み込むため調整済み）。
/// 惑星に近づいてもパネルやシートは出ず、プレイリストは
/// 衛星、曲は星として同じ空間に現れる。操作は天体と
/// 天文図のようなラベル＋リーダー線だけで構成する
struct SolarSystemView: View {
    @ObservedObject var session: PlaybackSession
    @ObservedObject private var player: PlayerController
    @ObservedObject private var chrome: MusicChromeState
    @ObservedObject private var waveform: MusicWaveformState
    @ObservedObject private var home: MusicHomeState
    @ObservedObject private var library: MusicLibraryState
    @ObservedObject private var search: MusicSearchState
    @ObservedObject private var lyricsState: MusicLyricsState
    @ObservedObject private var nav: MusicNavigationState
    @ObservedObject private var queueState: MusicQueueState
    @ObservedObject private var nowPlaying: MusicNowPlayingState
    @ObservedObject private var musicCache =
        MusicCacheStore.shared
    let state: MusicState
    /// 追従中の星系（0=ホーム 1=探す 2=ライブラリ）。
    /// 到着で入り、離脱でnilに戻る。取得トリガー用の
    /// musicNav.tab同期にだけ使う
    @Binding var focusedSystem: Int?
    /// 土星の衛星からスペースモードを終了する要求
    /// （切替演出はRootViewが担う）
    let onRequestSpaceModeOff: () -> Void

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    init(session: PlaybackSession, state: MusicState,
         focusedSystem: Binding<Int?>,
         onRequestSpaceModeOff: @escaping () -> Void) {
        self.session = session
        _player = ObservedObject(
            wrappedValue: session.player)
        _chrome = ObservedObject(wrappedValue: state.chrome)
        _waveform = ObservedObject(
            wrappedValue: state.waveform)
        _home = ObservedObject(wrappedValue: state.home)
        _library = ObservedObject(
            wrappedValue: state.library)
        _search = ObservedObject(wrappedValue: state.search)
        _lyricsState = ObservedObject(
            wrappedValue: state.lyricsState)
        _nav = ObservedObject(wrappedValue: state.nav)
        _queueState = ObservedObject(
            wrappedValue: state.queueState)
        _nowPlaying = ObservedObject(
            wrappedValue: state.nowPlaying)
        self.state = state
        _focusedSystem = focusedSystem
        self.onRequestSpaceModeOff = onRequestSpaceModeOff
    }

    // MARK: - 惑星の定義（実物比）

    private struct PlanetSpec: Identifiable {
        let id: String
        /// 星系番号（設定の土星だけnil）
        let systemIndex: Int?
        let kind: GalaxyPlanetKind
        let labelKey: String
        let nameKey: String
        /// 軌道半径（AU）
        let au: Double
        /// 直径（地球=1）
        let diameterRatio: Double
        /// 公転周期（日）
        let periodDays: Double
        /// 初期位相（ラジアン）
        let phase: Double
        /// 公転速度（km/s、表示用）
        let orbitalSpeed: Double
        /// 追従時のカメラズーム
        let focusZoom: Double
        let light: Color
        let dark: Color
    }

    private static let planets: [PlanetSpec] = [
        PlanetSpec(
            id: "earth", systemIndex: 0, kind: .earth,
            labelKey: "ホーム", nameKey: "地球",
            au: 1.0, diameterRatio: 1.0,
            periodDays: 365.25, phase: 2.4,
            orbitalSpeed: 29.8, focusZoom: 7.0,
            light: Color(red: 0.45, green: 0.68, blue: 0.92),
            dark: Color(red: 0.05, green: 0.22, blue: 0.48)),
        PlanetSpec(
            id: "mars", systemIndex: 1, kind: .mars,
            labelKey: "探す", nameKey: "火星",
            au: 1.52, diameterRatio: 0.53,
            periodDays: 687, phase: 5.1,
            orbitalSpeed: 24.1, focusZoom: 9.0,
            light: Color(red: 0.88, green: 0.55, blue: 0.36),
            dark: Color(red: 0.48, green: 0.22, blue: 0.13)),
        PlanetSpec(
            id: "jupiter", systemIndex: 2, kind: .jupiter,
            labelKey: "ライブラリ", nameKey: "木星",
            au: 5.2, diameterRatio: 11.0,
            periodDays: 4333, phase: 0.7,
            orbitalSpeed: 13.1, focusZoom: 1.7,
            light: Color(red: 0.92, green: 0.82, blue: 0.66),
            dark: Color(red: 0.55, green: 0.40, blue: 0.26)),
        PlanetSpec(
            id: "saturn", systemIndex: nil, kind: .saturn,
            labelKey: "設定", nameKey: "土星",
            au: 9.58, diameterRatio: 9.45,
            periodDays: 10759, phase: 3.6,
            orbitalSpeed: 9.7, focusZoom: 1.9,
            light: Color(red: 0.90, green: 0.82, blue: 0.62),
            dark: Color(red: 0.58, green: 0.48, blue: 0.32)),
    ]

    /// 時間圧縮: 地球1年=12秒（周期比は実物通り）
    private static let daysPerSecond = 365.25 / 12.0
    /// 軌道面の傾きによる縦圧縮（3D感）
    private static let tilt: CGFloat = 0.62
    /// ズーム1で1AUあたりのpt数（基準幅390pt）。
    /// 土星軌道（9.58AU）が画面幅に収まる値
    private static let baseScale: CGFloat = 16.5
    /// 全体表示のズーム。土星軌道の外側にも黒い
    /// 空間を残し、惑星が中央に固まって見えない構図
    private static let overviewZoom: Double = 0.85

    // MARK: - シミュレーション状態

    @State private var simEpoch = Date()
    @State private var simOffsetDays: Double = 0
    @State private var simPausedAt: Date?
    /// カメラ中心（AU、yは画面下向き）とズーム
    @State private var camCenter = CGPoint.zero
    @State private var camZoom: Double = overviewZoom
    /// 慣性速度（AU/秒とズーム対数/秒）
    @State private var panVelocity = CGVector.zero
    @State private var zoomVelocity: Double = 0
    /// 直近フレームの実効カメラ（ジェスチャ開始時の
    /// 飛行キャンセル等で使う）
    @State private var effectiveCenter = CGPoint.zero
    @State private var effectiveZoom: Double = 1
    @State private var viewSize = CGSize(width: 390,
                                         height: 844)

    private struct Flight {
        /// 行き先惑星ID（nilは全体表示へ帰還）
        var targetID: String?
        var startCenter: CGPoint
        var startZoom: Double
        var startDate: Date
        var duration: Double
    }
    @State private var flight: Flight?
    /// 追従中の惑星ID（"sun"含む）
    @State private var focusedID: String?

    // ジェスチャ用
    @State private var dragStartCenter: CGPoint?
    @State private var lastDragDistance: CGFloat = 0
    @State private var lastDragEndedAt = Date.distantPast
    @State private var pinchStartZoom: Double?
    @State private var pinchLastValue: Double = 1
    @State private var pinchLastAt = Date()

    // おすすめ曲の彗星
    @State private var recommendations: [MusicItem] = []
    @State private var recommendationsVersion = -1
    @State private var cometItem: MusicItem?
    @State private var cometStart = Date()
    @State private var cometFromLeft = true
    @State private var nextCometAt =
        Date().addingTimeInterval(6)

    // 近接表示（衛星・曲の星）
    /// 展開中の衛星／一覧。itemsがnilの間は
    /// nav.openedTracks（取得結果）を星として出す
    private struct ExpandedList {
        var title: String
        var items: [MusicItem]?
        var sourceBrowseID: String?
    }
    @State private var expanded: ExpandedList?
    /// 曲の星の層（1層24曲。層をめくって辿る）
    @State private var trackLayer = 0
    /// 衛星の層（1層8衛星）
    @State private var moonLayer = 0
    @FocusState private var searchFieldFocused: Bool
    @State private var searchText = ""

    // 土星の衛星に割り当てる主要設定
    @AppStorage(Settings.offlineModeKey)
    private var offlineModeSetting = false
    @AppStorage(Settings.musicCrossfadeKey)
    private var crossfadeSetting = false
    @AppStorage(Settings.musicGaplessKey)
    private var gaplessSetting = false
    @AppStorage(Settings.musicArtworkQualityKey)
    private var artworkQualitySetting = 720
    @State private var audioQualitySetting =
        Settings.musicAudioQualityKbps

    private var track: VideoItem? {
        session.isMusicTrack ? session.currentVideo : nil
    }

    private var glowColor: Color {
        guard let track,
              let palette = chrome.artworkPalettes[track.id],
              palette.count == 6 else {
            return Color(red: 0.45, green: 0.58, blue: 0.85)
        }
        let maxC = max(palette[0], palette[1], palette[2])
        guard maxC > 0.01 else { return .white }
        let scale = 0.95 / maxC
        func brightened(_ component: Double) -> Double {
            min(component * scale * 0.85 + 0.15, 1)
        }
        return Color(red: brightened(palette[0]),
                     green: brightened(palette[1]),
                     blue: brightened(palette[2]))
    }

    /// シミュレーションを止めるか（シート・再生画面に
    /// 覆われている間とReduce Motion時）
    private var simPaused: Bool {
        reduceMotion || state.sheetCovering
            || nowPlaying.nowPlayingProgress > 0.5
    }

    private func simDays(at date: Date) -> Double {
        if reduceMotion { return simOffsetDays }
        let end = simPausedAt ?? date
        return simOffsetDays
            + end.timeIntervalSince(simEpoch)
                * Self.daysPerSecond
    }

    /// 惑星の世界座標（AU、yは画面下向き）
    private func planetPosition(_ spec: PlanetSpec,
                                days: Double) -> CGPoint {
        let angle = spec.phase
            + 2 * Double.pi * days / spec.periodDays
        return CGPoint(x: cos(angle) * spec.au,
                       y: sin(angle) * spec.au)
    }

    private func spec(for id: String?) -> PlanetSpec? {
        Self.planets.first { $0.id == id }
    }

    // MARK: - カメラ

    private struct Camera {
        var center: CGPoint
        var zoom: Double
    }

    /// その時刻の実効カメラ。飛行中は開始点から
    /// 移動し続ける行き先へ補間し、追従中は惑星に
    /// 張り付く（衛星や曲の星が周りに広がるよう、
    /// 惑星は画面のやや上寄りに置く）
    private func camera(at date: Date, size: CGSize)
        -> Camera {
        let days = simDays(at: date)
        if let flight {
            let raw: Double = date
                .timeIntervalSince(flight.startDate)
                / flight.duration
            let t: Double = min(max(raw, 0), 1)
            let eased: Double = t * t * (3 - 2 * t)
            let target = flightTarget(flight, days: days,
                                      size: size)
            return Camera(
                center: CGPoint(
                    x: flight.startCenter.x
                        + (target.center.x
                           - flight.startCenter.x)
                            * CGFloat(eased),
                    y: flight.startCenter.y
                        + (target.center.y
                           - flight.startCenter.y)
                            * CGFloat(eased)),
                zoom: exp(log(flight.startZoom)
                          + (log(target.zoom)
                             - log(flight.startZoom)) * eased))
        }
        if let focusedID {
            return focusCamera(id: focusedID, days: days,
                               size: size)
        }
        return Camera(center: camCenter, zoom: camZoom)
    }

    private func flightTarget(_ flight: Flight,
                              days: Double,
                              size: CGSize) -> Camera {
        guard let targetID = flight.targetID else {
            return Camera(center: .zero,
                          zoom: Self.overviewZoom)
        }
        return focusCamera(id: targetID, days: days,
                           size: size)
    }

    private func focusCamera(id: String, days: Double,
                             size: CGSize) -> Camera {
        if id == "sun" {
            return Camera(center: CGPoint(x: 0, y: 0.55),
                          zoom: 2.2)
        }
        guard let spec = spec(for: id) else {
            return Camera(center: .zero,
                          zoom: Self.overviewZoom)
        }
        var center = planetPosition(spec, days: days)
        // 惑星を画面の高さ38%の位置に置き、周りに
        // 衛星と曲の星が広がる余地を残す
        let scale = scalePoints(zoom: spec.focusZoom,
                                size: size)
        center.y += (0.50 - 0.38) * size.height
            / (scale * Self.tilt)
        return Camera(center: center, zoom: spec.focusZoom)
    }

    /// 1AUあたりのpt数
    private func scalePoints(zoom: Double,
                             size: CGSize) -> CGFloat {
        Self.baseScale * CGFloat(zoom)
            * min(max(size.width / 390, 0.82), 1.15)
    }

    private func screenPosition(world: CGPoint,
                                camera: Camera,
                                size: CGSize) -> CGPoint {
        let scale = scalePoints(zoom: camera.zoom, size: size)
        return CGPoint(
            x: size.width / 2
                + (world.x - camera.center.x) * scale,
            y: size.height / 2
                + (world.y - camera.center.y)
                    * scale * Self.tilt)
    }

    // MARK: - 本体

    var body: some View {
        GeometryReader { geo in
            TimelineView(
                .animation(minimumInterval: 1.0 / 30.0,
                           paused: simPaused)
            ) { timeline in
                let date = timeline.date
                let cam = camera(at: date, size: geo.size)
                ZStack {
                    spaceBackground
                    orbitCanvas(date: date, camera: cam,
                                size: geo.size)
                    sunView(date: date, camera: cam,
                            size: geo.size)
                    ForEach(Self.planets) { spec in
                        planetView(spec, date: date,
                                   camera: cam, size: geo.size)
                    }
                    asteroidTapTargets(date: date,
                                       camera: cam,
                                       size: geo.size)
                    focusLayer(date: date, camera: cam,
                               size: geo.size)
                    cometView(date: date, size: geo.size)
                    hud(date: date, camera: cam)
                }
                .onChange(of: date) { _, newDate in
                    step(date: newDate, size: geo.size)
                }
            }
            .onChange(of: geo.size, initial: true) {
                _, newSize in
                viewSize = newSize
            }
            .simultaneousGesture(dragGesture(size: geo.size))
            .simultaneousGesture(pinchGesture)
        }
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .onChange(of: simPaused) { _, paused in
            // 止めている間の時間を公転に持ち込まない
            if paused {
                if simPausedAt == nil {
                    simPausedAt = Date()
                }
            } else if let pausedAt = simPausedAt {
                simOffsetDays += pausedAt
                    .timeIntervalSince(simEpoch)
                    * Self.daysPerSecond
                simEpoch = Date()
                simPausedAt = nil
            }
        }
        .onChange(of: state.nav.spaceSunFocusCounter) {
            _, _ in
            // ウィジェットタップ等の再生画面入口は
            // 太陽への飛行に読み替える
            if track != nil, focusedID != "sun" {
                fly(to: "sun")
            }
        }
        .onChange(of: track?.id) { _, newID in
            if focusedID == "sun", let newID {
                queueState.spaceLyricsRequest =
                    SpaceLyricsRequest(trackID: newID)
            }
        }
        .onChange(of: focusedSystem) { _, newValue in
            // Root側で星系が閉じたら全体表示へ飛んで帰る
            // （自分で離脱した場合はfocusedIDが既にnil
            // なので何もしない）
            if newValue == nil, let focusedID,
               spec(for: focusedID)?.systemIndex != nil {
                departHome()
            }
        }
    }

    /// 星空背景。カメラ位置を渡して視差を付ける。
    /// 近接表示も同じ空間の続きなので描き続け、
    /// シート等に覆われた時だけ止める
    private var spaceBackground: some View {
        let musicState = state
        let provider: () -> Bool = {
            AppVisibility.isActive
                && musicState.nav.galaxyMapVisible
                && musicState.nowPlaying
                    .nowPlayingProgress < 0.5
                && !musicState.sheetCovering
        }
        return ZStack {
            Color.black
            SpaceBackgroundView(
                isActive: provider(),
                fps: waveform.membraneFPS.rawValue,
                activeProvider: provider)
            Color.black.opacity(0.14)
            LinearGradient(
                colors: [.clear, .black.opacity(0.40)],
                startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - 軌道・小惑星帯・いいね星座・フレア

    private func orbitCanvas(date: Date, camera: Camera,
                             size: CGSize) -> some View {
        let days: Double = simDays(at: date)
        let scale: CGFloat = scalePoints(zoom: camera.zoom,
                                         size: size)
        let sunPos: CGPoint = screenPosition(
            world: .zero, camera: camera, size: size)
        let bass: Float = bassLevel(at: date)
        return Canvas { context, _ in
            drawOrbitRings(context: &context, scale: scale,
                           sunPos: sunPos)
            drawLikedConstellation(context: &context,
                                   camera: camera, size: size)
            drawAsteroidBelt(context: &context, days: days,
                             camera: camera, size: size)
            drawSolarFlare(context: &context, date: date,
                           camera: camera, sunPos: sunPos,
                           bass: bass)
        }
        .allowsHitTesting(false)
    }

    /// 軌道リング（実物比のAU半径、傾きで楕円に）
    private func drawOrbitRings(
        context: inout GraphicsContext,
        scale: CGFloat, sunPos: CGPoint) {
        for spec in Self.planets {
            let radiusX: CGFloat = CGFloat(spec.au) * scale
            guard radiusX < 6000 else { continue }
            let radiusY: CGFloat = radiusX * Self.tilt
            let rect = CGRect(x: sunPos.x - radiusX,
                              y: sunPos.y - radiusY,
                              width: radiusX * 2,
                              height: radiusY * 2)
            let focused: Bool = focusedID == spec.id
            let opacity: Double = focused ? 0.34 : 0.15
            let lineWidth: CGFloat = focused ? 1.1 : 0.7
            let color = Color(red: 0.65, green: 0.76,
                              blue: 1.0).opacity(opacity)
            context.stroke(Path(ellipseIn: rect),
                           with: .color(color),
                           lineWidth: lineWidth)
        }
    }

    /// いいね星座: いいねした曲の数だけ星が土星軌道の
    /// 外側（11.8AU）の環に並び、線で結ばれる。
    /// 全体表示でだけ見える
    private func drawLikedConstellation(
        context: inout GraphicsContext,
        camera: Camera, size: CGSize) {
        let likedCount: Int = min(queueState.likedIDs.count,
                                  36)
        guard likedCount >= 3, camera.zoom < 1.8 else {
            return
        }
        let fade: Double = min(
            max((1.8 - camera.zoom) / 0.8, 0), 1)
        let alpha: Double = 0.55 * fade
        var points: [CGPoint] = []
        points.reserveCapacity(likedCount)
        for index in 0..<likedCount {
            let jitter: Double = sin(Double(index) * 12.9898)
                * 0.35
            let fraction: Double = Double(index)
                / Double(likedCount)
            let angle: Double = fraction * 2 * Double.pi
                + jitter * 0.12
            let radius: Double = 11.8 + jitter
            let world = CGPoint(x: cos(angle) * radius,
                                y: sin(angle) * radius)
            points.append(screenPosition(world: world,
                                         camera: camera,
                                         size: size))
        }
        var line = Path()
        line.move(to: points[0])
        for point in points.dropFirst() {
            line.addLine(to: point)
        }
        line.closeSubpath()
        context.stroke(
            line,
            with: .color(Color.white.opacity(alpha * 0.35)),
            lineWidth: 0.7)
        for point in points {
            let rect = CGRect(x: point.x - 1.6,
                              y: point.y - 1.6,
                              width: 3.2, height: 3.2)
            context.fill(
                Path(ellipseIn: rect),
                with: .color(Color.white.opacity(alpha)))
        }
    }

    /// キュー小惑星帯: キューの曲が火星と木星の間
    /// （2.35〜3.15AU、実在の小惑星帯）をケプラーの
    /// 法則（周期∝半径^1.5）で周回する
    private func drawAsteroidBelt(
        context: inout GraphicsContext, days: Double,
        camera: Camera, size: CGSize) {
        let queue = queueState.queue
        guard !queue.isEmpty else { return }
        let rockColor = Color(red: 0.85, green: 0.78,
                              blue: 0.66).opacity(0.85)
        for (index, _) in queue.prefix(28).enumerated() {
            let world: CGPoint = asteroidPosition(
                index: index, days: days)
            let point: CGPoint = screenPosition(
                world: world, camera: camera, size: size)
            guard point.x > -20, point.x < size.width + 20,
                  point.y > -20,
                  point.y < size.height + 20 else {
                continue
            }
            let isCurrent: Bool = index == queueState.queueIndex
            let radius: CGFloat = isCurrent ? 4.2 : 2.3
            if isCurrent {
                let glow = CGRect(x: point.x - 9,
                                  y: point.y - 9,
                                  width: 18, height: 18)
                context.fill(
                    Path(ellipseIn: glow),
                    with: .color(glowColor.opacity(0.30)))
            }
            let rect = CGRect(x: point.x - radius,
                              y: point.y - radius,
                              width: radius * 2,
                              height: radius * 2)
            let color: Color = isCurrent ? .white : rockColor
            context.fill(Path(ellipseIn: rect),
                         with: .color(color))
        }
    }

    /// ビートの太陽フレア: 低音で中心（太陽）が
    /// 炎の筋を噴く
    private func drawSolarFlare(
        context: inout GraphicsContext, date: Date,
        camera: Camera, sunPos: CGPoint, bass: Float) {
        guard track != nil, player.isPlaybackActive,
              bass > 0.06, !reduceMotion else { return }
        let diameter: CGFloat = sunDiameter(zoom: camera.zoom)
        let now: Double = date.timeIntervalSinceReferenceDate
        let inner: CGFloat = diameter * 0.52
        let color = glowColor.opacity(Double(bass) * 0.55)
        for index in 0..<24 {
            let angle: Double = Double(index) / 24
                * 2 * Double.pi + now * 0.15
            let wobble: Double = 0.6 + 0.4
                * sin(Double(index) * 7.3 + now * 6)
            let length: CGFloat = diameter * CGFloat(bass)
                * 0.85 * CGFloat(wobble)
            let outer: CGFloat = inner + length
            var ray = Path()
            ray.move(to: CGPoint(
                x: sunPos.x + cos(angle) * inner,
                y: sunPos.y + sin(angle) * inner))
            ray.addLine(to: CGPoint(
                x: sunPos.x + cos(angle) * outer,
                y: sunPos.y + sin(angle) * outer))
            context.stroke(ray, with: .color(color),
                           lineWidth: 2.2)
        }
    }

    /// 小惑星（キュー曲）の世界座標
    private func asteroidPosition(index: Int,
                                  days: Double) -> CGPoint {
        let radius = 2.35
            + Double((index * 37) % 80) / 100.0
        let period = 365.25 * pow(radius, 1.5)
        let angle = Double(index) * 2.39996
            + 2 * Double.pi * days / period
        return CGPoint(x: cos(angle) * radius,
                       y: sin(angle) * radius)
    }

    /// 小惑星のタップ判定（見た目より広く取る）。
    /// 自由航行中と太陽近接時だけ出す
    @ViewBuilder
    private func asteroidTapTargets(date: Date,
                                    camera: Camera,
                                    size: CGSize) -> some View {
        if focusedID == nil || focusedID == "sun",
           flight == nil,
           !queueState.queue.isEmpty {
            let days = simDays(at: date)
            ForEach(Array(queueState.queue.prefix(28)
                        .enumerated()),
                    id: \.offset) { index, item in
                let point = screenPosition(
                    world: asteroidPosition(index: index,
                                            days: days),
                    camera: camera, size: size)
                if point.x > -30, point.x < size.width + 30,
                   point.y > -30, point.y < size.height + 30 {
                    Button {
                        guard !dragSuppressed() else { return }
                        queueState.spaceQueueJumpRequest =
                            SpaceQueueJumpRequest(index: index)
                    } label: {
                        Color.clear
                            .frame(width: 30, height: 30)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .position(point)
                    .accessibilityLabel(
                        "\(item.title)、\(L("再生"))")
                }
            }
        }
    }

    private func bassLevel(at date: Date) -> Float {
        let levels = WaveformAnalyzer.shared
            .interpolatedLevels(at: date)
        guard !levels.isEmpty else { return 0 }
        return levels.prefix(8).reduce(0, +)
            / Float(max(min(levels.count, 8), 1))
    }

    // MARK: - 太陽（再生中の曲）

    private func sunDiameter(zoom: Double) -> CGFloat {
        CGFloat(min(120, max(26, 38 * pow(zoom, 0.35))))
    }

    private func sunView(date: Date, camera: Camera,
                         size: CGSize) -> some View {
        let pos = screenPosition(world: .zero, camera: camera,
                                 size: size)
        let diameter = sunDiameter(zoom: camera.zoom)
        let bass = bassLevel(at: date)
        let progress: Double = {
            guard track != nil, player.duration > 0 else {
                return 0
            }
            return min(max(player.currentTime
                           / player.duration, 0), 1)
        }()
        return Button {
            guard !dragSuppressed() else { return }
            if focusedID == "sun" {
                if track != nil {
                    player.togglePlayPause()
                } else {
                    fly(to: "earth")
                }
            } else {
                fly(to: "sun")
            }
        } label: {
            ZStack {
                SpacePlanetGlow(color: glowColor, opacity: 0.20,
                                diameter: diameter * 2.1)
                if let track, let url = track.thumbnailURL {
                    CachedImage(
                        url: url.isFileURL
                            ? url
                            : MusicArtworkURL.transform(
                                url, size: 720),
                        maxPixelSize: 720, fadesIn: false)
                        .frame(width: diameter, height: diameter)
                        .clipped()
                        .clipShape(Circle())
                } else {
                    GalaxyProceduralPlanet(
                        kind: .jupiter,
                        light: Color(red: 0.95, green: 0.80,
                                     blue: 0.55),
                        dark: Color(red: 0.62, green: 0.36,
                                    blue: 0.16),
                        diameter: diameter)
                }
                // 太陽自体は光源なので昼夜の影は付けない
                // 再生進行の公転リング: 曲の進行が
                // 太陽の周りを1周する
                if track != nil {
                    Circle()
                        .stroke(Color.white.opacity(0.16),
                                lineWidth: 1.6)
                        .frame(width: diameter + 16,
                               height: diameter + 16)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(glowColor.opacity(0.9),
                                style: StrokeStyle(
                                    lineWidth: 2.4,
                                    lineCap: .round))
                        .frame(width: diameter + 16,
                               height: diameter + 16)
                        .rotationEffect(.degrees(-90))
                }
            }
            .frame(width: diameter + 34,
                   height: diameter + 34)
            .contentShape(Circle())
            .scaleEffect(1 + CGFloat(bass) * 0.03)
        }
        .buttonStyle(.plain)
        .position(pos)
        .zIndex(2)
        .accessibilityLabel(
            track.map {
                "\($0.title)、\(L(player.isPlaybackActive
                    ? "一時停止" : "再生"))"
            } ?? L("再生中の曲がありません"))
    }

    // MARK: - 惑星

    private func planetDiameter(_ spec: PlanetSpec,
                                zoom: Double,
                                depth: Double) -> CGFloat {
        // 直径比は実物通り。絶対サイズは全体表示で
        // 地球が小さな点になる倍率にし、ズームでは
        // 視野に合わせて緩やかに育てる
        CGFloat(max(3, 6.4 * spec.diameterRatio
                    * pow(zoom, 0.8) * depth))
    }

    private func planetView(_ spec: PlanetSpec, date: Date,
                            camera: Camera,
                            size: CGSize) -> some View {
        let days = simDays(at: date)
        let world = planetPosition(spec, days: days)
        let pos = screenPosition(world: world, camera: camera,
                                 size: size)
        // 奥行き: 太陽の向こう側（y負）は小さく暗く、
        // 手前は大きく明るく（立体感）
        let depthSin: Double = Double(world.y) / spec.au
        let depth: Double = 0.86 + 0.14 * depthSin
        let diameter = planetDiameter(spec, zoom: camera.zoom,
                                      depth: depth)
        let isFocused = focusedID == spec.id
        let sunPos = screenPosition(world: .zero,
                                    camera: camera, size: size)
        // マーカーは太陽・他の惑星・他のマーカー・
        // 画面端と重ならない方向へ退避させる
        // （全体表示で惑星が固まってもラベルで辿れる）
        let marker = markerPlacement(
            spec, pos: pos, diameter: diameter,
            days: days, camera: camera, size: size,
            sunPos: sunPos)
        let showMarker = !isFocused && diameter < 170
        return ZStack {
            Button {
                guard !dragSuppressed() else { return }
                if !isFocused {
                    fly(to: spec.id)
                }
            } label: {
                ZStack {
                    SpacePlanetGlow(
                        color: spec.dark, opacity: 0.10,
                        diameter: diameter * 1.9)
                    if spec.kind == .saturn {
                        SaturnRingView(diameter: diameter)
                    }
                    ZStack {
                        GalaxyProceduralPlanet(
                            kind: spec.kind,
                            light: spec.light, dark: spec.dark,
                            diameter: diameter)
                        // 光源は中心の太陽。昼側は太陽を
                        // 向き、ターミネーターは反対側に付く
                        SpacePlanetShade(
                            glowColor: spec.light,
                            lightDirection: CGVector(
                                dx: sunPos.x - pos.x,
                                dy: sunPos.y - pos.y))
                        if spec.kind == .saturn {
                            // 環の影が本体に落ちる細い帯
                            Capsule()
                                .fill(Color.black.opacity(0.30))
                                .frame(width: diameter * 1.04,
                                       height: diameter * 0.075)
                                .rotationEffect(.degrees(-16))
                                .offset(y: diameter * 0.12)
                                .blur(radius: diameter * 0.02)
                        }
                    }
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
                    .drawingGroup()
                    if spec.kind == .saturn {
                        SaturnRingView(diameter: diameter)
                            .mask(alignment: .bottom) {
                                Rectangle()
                                    .frame(
                                        width: diameter * 2.45,
                                        height: diameter * 0.36)
                            }
                    }
                }
                .frame(width: max(diameter * 1.5, 44),
                       height: max(diameter * 1.3, 44))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .position(pos)
            .opacity(focusedID != nil && !isFocused
                     ? 0.35 : 0.72 + 0.28 * depth)
            // 太陽の向こう側では太陽の後ろ、手前では前
            .zIndex(depthSin < 0 ? 1 : 3)
            .accessibilityLabel(
                "\(L(spec.labelKey)) · \(L(spec.nameKey))")
            if showMarker {
                planetMarker(spec, position: marker.point,
                             flipped: marker.flipped)
            }
        }
    }


    /// マーカーの置き場所。惑星の周囲8方向の候補を
    /// 太陽・他の惑星・他のマーカー・画面端との
    /// 重なりで採点し、最も空いた方向を選ぶ。
    /// 基本は太陽と反対方向（外側）を優先する
    private func markerPlacement(
        _ spec: PlanetSpec, pos: CGPoint,
        diameter: CGFloat, days: Double,
        camera: Camera, size: CGSize,
        sunPos: CGPoint) -> (point: CGPoint, flipped: Bool) {
        let outwardAngle: Double = atan2(
            Double(pos.y - sunPos.y),
            Double(pos.x - sunPos.x))
        let offset: CGFloat = diameter / 2 + 42
        // 避ける対象（中心と半径）: 太陽と他の惑星
        var obstacles: [(point: CGPoint, radius: CGFloat)] =
            [(sunPos,
              sunDiameter(zoom: camera.zoom) / 2 + 30)]
        var otherMarkers: [CGPoint] = []
        for other in Self.planets where other.id != spec.id {
            let otherWorld: CGPoint = planetPosition(
                other, days: days)
            let otherPos: CGPoint = screenPosition(
                world: otherWorld, camera: camera, size: size)
            let otherDepth: Double = 0.86 + 0.14
                * Double(otherWorld.y) / other.au
            let otherDiameter: CGFloat = planetDiameter(
                other, zoom: camera.zoom, depth: otherDepth)
            obstacles.append(
                (otherPos, otherDiameter / 2 + 26))
            // 他マーカーの既定位置（外側）も避ける
            let otherAngle: Double = atan2(
                Double(otherPos.y - sunPos.y),
                Double(otherPos.x - sunPos.x))
            let otherOffset: CGFloat = otherDiameter / 2 + 42
            otherMarkers.append(CGPoint(
                x: otherPos.x
                    + CGFloat(cos(otherAngle)) * otherOffset,
                y: otherPos.y
                    + CGFloat(sin(otherAngle)) * otherOffset))
        }
        let turns: [Double] = [0, 0.7, -0.7, 1.4, -1.4,
                               2.1, -2.1, Double.pi]
        var bestPoint = pos
        var bestScore: Double = -Double.infinity
        var bestFlipped = false
        for turn in turns {
            let angle: Double = outwardAngle + turn
            let candidate = CGPoint(
                x: pos.x + CGFloat(cos(angle)) * offset,
                y: pos.y + CGFloat(sin(angle)) * offset)
            var score: Double = -abs(turn) * 7
            // 画面端（ラベル幅と上下の余白）
            score -= Double(max(64 - candidate.x, 0)) * 2.2
            score -= Double(max(
                candidate.x - (size.width - 64), 0)) * 2.2
            score -= Double(max(78 - candidate.y, 0)) * 2.2
            score -= Double(max(
                candidate.y - (size.height - 72), 0)) * 2.2
            for obstacle in obstacles {
                let distance: CGFloat = hypot(
                    candidate.x - obstacle.point.x,
                    candidate.y - obstacle.point.y)
                if distance < obstacle.radius {
                    score -= Double(
                        obstacle.radius - distance) * 3
                }
            }
            for otherMarker in otherMarkers {
                let distance: CGFloat = hypot(
                    candidate.x - otherMarker.x,
                    candidate.y - otherMarker.y)
                if distance < 82 {
                    score -= Double(82 - distance) * 1.6
                }
            }
            if score > bestScore {
                bestScore = score
                bestPoint = candidate
                bestFlipped = cos(angle) < 0
            }
        }
        return (bestPoint, bestFlipped)
    }

    private var markerLeaderLine: some View {
        Rectangle()
            .fill(Color(red: 0.75, green: 0.82,
                        blue: 1.0).opacity(0.45))
            .frame(width: 18, height: 1)
    }

    /// 惑星マーカー（リーダー線＋機能名・惑星名・AU）。
    /// 惑星の左側に置く時は文字と線の左右を入れ替える
    private func planetMarker(_ spec: PlanetSpec,
                              position: CGPoint,
                              flipped: Bool) -> some View {
        Button {
            guard !dragSuppressed() else { return }
            fly(to: spec.id)
        } label: {
            HStack(spacing: 7) {
                if !flipped {
                    markerLeaderLine
                }
                VStack(alignment: flipped ? .trailing
                       : .leading, spacing: 0) {
                    Text(verbatim: L(spec.labelKey))
                        .font(.system(size: 12, weight: .bold))
                        .shadow(color: .black.opacity(0.85),
                                radius: 5)
                    Text(verbatim: "\(L(spec.nameKey)) · "
                         + String(format: "%.2f AU", spec.au))
                        .font(.system(size: 9.5))
                        .foregroundColor(.white.opacity(0.62))
                        .shadow(color: .black.opacity(0.85),
                                radius: 5)
                }
                if flipped {
                    markerLeaderLine
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(position)
        .zIndex(4)
        .accessibilityLabel(
            "\(L(spec.labelKey)) · \(L(spec.nameKey))")
    }

    // MARK: - おすすめ曲の彗星

    /// 彗星の画面位置（進行度0〜1）。画面を斜めに
    /// 横切り、尾は進行方向の逆へ伸びる
    private func cometPosition(progress: Double,
                               size: CGSize) -> CGPoint {
        let x = cometFromLeft
            ? -0.12 + progress * 1.24
            : 1.12 - progress * 1.24
        let y = 0.20 + progress * 0.30
            - sin(progress * Double.pi) * 0.05
        return CGPoint(x: CGFloat(x) * size.width,
                       y: CGFloat(y) * size.height)
    }

    /// 彗星の尾。頭から離れるほど薄く細く
    private func drawCometTail(
        context: inout GraphicsContext,
        head: CGPoint, tail: CGPoint) {
        let deltaX: CGFloat = tail.x - head.x
        let deltaY: CGFloat = tail.y - head.y
        for segment in 0..<14 {
            let t0: Double = Double(segment) / 14
            let t1: Double = Double(segment + 1) / 14
            let p0 = CGPoint(
                x: head.x + deltaX * CGFloat(t0),
                y: head.y + deltaY * CGFloat(t0))
            let p1 = CGPoint(
                x: head.x + deltaX * CGFloat(t1),
                y: head.y + deltaY * CGFloat(t1))
            var path = Path()
            path.move(to: p0)
            path.addLine(to: p1)
            let opacity: Double = 0.55 * (1 - t0)
            let width: CGFloat = CGFloat(5 * (1 - t0) + 0.6)
            context.stroke(
                path,
                with: .color(glowColor.opacity(opacity)),
                lineWidth: width)
        }
    }

    @ViewBuilder
    private func cometView(date: Date,
                           size: CGSize) -> some View {
        if let item = cometItem, focusedID == nil {
            let progress = date.timeIntervalSince(cometStart)
                / 8.0
            if progress >= 0, progress <= 1 {
                let pos = cometPosition(progress: progress,
                                        size: size)
                let tailPos = cometPosition(
                    progress: max(progress - 0.16, 0),
                    size: size)
                ZStack {
                    Canvas { context, _ in
                        drawCometTail(context: &context,
                                      head: pos, tail: tailPos)
                    }
                    .allowsHitTesting(false)
                    Button {
                        guard !dragSuppressed() else { return }
                        if let index = recommendations
                            .firstIndex(where: {
                                $0.id == item.id
                            }) {
                            queueState.spacePlayRequest =
                                SpacePlayRequest(
                                    items: recommendations,
                                    startAt: index)
                        }
                        cometItem = nil
                        nextCometAt = Date()
                            .addingTimeInterval(25)
                    } label: {
                        HStack(spacing: 8) {
                            if let url = item.thumbnailURL {
                                CachedImage(
                                    url: url.isFileURL
                                        ? url
                                        : MusicArtworkURL
                                            .transform(url,
                                                       size: 128),
                                    maxPixelSize: 128,
                                    fadesIn: false)
                                    .frame(width: 34, height: 34)
                                    .clipped()
                                    .clipShape(Circle())
                                    .overlay {
                                        Circle().stroke(
                                            Color.white
                                                .opacity(0.5),
                                            lineWidth: 1)
                                    }
                            }
                            VStack(alignment: .leading,
                                   spacing: 1) {
                                Text(verbatim:
                                    "✦ \(L("おすすめ"))")
                                    .font(.system(
                                        size: 9.5,
                                        weight: .bold))
                                    .foregroundColor(glowColor)
                                Text(verbatim: item.title)
                                    .font(.system(
                                        size: 12.5,
                                        weight: .semibold))
                                    .lineLimit(1)
                                Text(verbatim: item.subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(
                                        .white.opacity(0.62))
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .shadow(color: .black.opacity(0.85),
                                radius: 6)
                        .contentShape(Rectangle())
                        .frame(maxWidth: size.width * 0.72)
                    }
                    .buttonStyle(.plain)
                    .position(pos)
                    .accessibilityLabel(
                        "\(L("おすすめ"))、\(item.title)、\(L("再生"))")
                }
                .zIndex(6)
                .transition(.opacity)
            }
        }
    }

    // MARK: - HUD（ラベル文字だけ）

    /// 天文図の注記のような文字ラベル。枠も背景も付けず、
    /// 影だけで星空から浮かせる
    private func spaceLabel(_ text: String,
                            size: CGFloat = 12.5,
                            weight: Font.Weight = .semibold,
                            opacity: Double = 0.92) -> some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: weight))
            .foregroundColor(.white.opacity(opacity))
            .shadow(color: .black.opacity(0.85), radius: 5)
    }

    private func hud(date: Date, camera: Camera) -> some View {
        let years = simDays(at: date) / 365.25
        return VStack(spacing: 0) {
            ZStack {
                VStack(spacing: 3) {
                    Text(verbatim: "✦ SPACE MODE")
                        .font(.system(size: 10.5,
                                      weight: .semibold))
                        .tracking(3.2)
                        .foregroundColor(
                            Color(red: 0.75, green: 0.79,
                                  blue: 1.0).opacity(0.9))
                    Text(verbatim: L("太陽系"))
                        .font(.system(size: 21,
                                      weight: .heavy))
                        .shadow(color: Color(
                            red: 0.45, green: 0.55, blue: 1.0)
                            .opacity(0.35), radius: 10)
                }
                .opacity(focusedID == nil ? 1 : 0)
                HStack(alignment: .top) {
                    if focusedID != nil || flight != nil {
                        Button {
                            departHome()
                        } label: {
                            spaceLabel("← \(L("宇宙へ戻る"))")
                                .padding(.horizontal, 8)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("宇宙へ戻る"))
                    }
                    Spacer()
                    if focusedID == nil, flight == nil,
                       (camera.zoom > 1.25
                        || hypot(camera.center.x,
                                 camera.center.y) > 1.2) {
                        Button {
                            departHome()
                        } label: {
                            spaceLabel(L("全体表示"))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            Spacer()
            if focusedID == "sun" {
                sunLabels
                    .padding(.horizontal, 26)
                    .padding(.bottom, 40)
            } else if focusedID == nil {
                VStack(spacing: 3) {
                    spaceLabel(
                        L("ピンチで航行 · 惑星タップで飛行"),
                        size: 11.5, weight: .regular,
                        opacity: 0.72)
                    spaceLabel(
                        hudSubline(years: years,
                                   camera: camera),
                        size: 10.5, weight: .regular,
                        opacity: 0.48)
                }
                .padding(.bottom, 22)
                .allowsHitTesting(false)
            }
        }
        .zIndex(7)
    }

    private func hudSubline(years: Double,
                            camera: Camera) -> String {
        var parts = [
            String(format: L("シミュレーション %.2f 年経過"),
                   years),
            String(format: "×%.1f", camera.zoom),
        ]
        let liked = queueState.likedIDs.count
        if liked > 0 {
            parts.append("\(L("いいね星座")) \(liked)")
        }
        if !queueState.queue.isEmpty {
            parts.append(
                "\(L("キュー小惑星帯")) \(queueState.queue.count)")
        }
        return parts.joined(separator: " · ")
    }

    /// 太陽に近づいた時の曲情報と操作。カードは出さず、
    /// 曲名・歌詞1行・操作ラベルが空間に浮かぶだけ
    private var sunLabels: some View {
        VStack(spacing: 14) {
            VStack(spacing: 5) {
                spaceLabel(track?.title
                           ?? L("再生中の曲がありません"),
                           size: 17, weight: .bold)
                    .lineLimit(1)
                spaceLabel(track?.channelTitle
                           ?? L("惑星をタップして曲を探す"),
                           size: 12.5, weight: .regular,
                           opacity: 0.62)
                    .lineLimit(1)
                if let line = currentLyricLine {
                    spaceLabel(line, size: 13,
                               weight: .regular,
                               opacity: 0.85)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
            }
            if track != nil {
                // 進行は細い線。タップ／ドラッグでシーク
                sunSeekBar
                HStack(spacing: 26) {
                    sunControlLabel(
                        L("前の曲"), active: true) {
                        session.musicPreviousHandler?()
                    }
                    sunControlLabel(
                        L(player.isPlaybackActive
                          ? "一時停止" : "再生"),
                        active: true, size: 15) {
                        player.togglePlayPause()
                    }
                    sunControlLabel(
                        L("次の曲"), active: true) {
                        session.musicNextHandler?()
                    }
                }
                HStack(spacing: 26) {
                    sunControlLabel(
                        L("シャッフル"),
                        active: queueState.shuffleOn) {
                        queueState.spaceControlRequest =
                            SpaceControlRequest(kind: .shuffle)
                    }
                    sunControlLabel(
                        "\(L("リピート"))"
                        + (queueState.repeatMode == 2
                           ? " 1"
                           : queueState.repeatMode == 1
                               ? " ✓" : ""),
                        active: queueState.repeatMode != 0) {
                        queueState.repeatMode =
                            (queueState.repeatMode + 1) % 3
                    }
                    sunControlLabel(
                        L("いいね"),
                        active: track.map {
                            queueState.likedIDs.contains($0.id)
                        } ?? false) {
                        queueState.spaceControlRequest =
                            SpaceControlRequest(kind: .like)
                    }
                }
            }
        }
    }


    /// 太陽近接時の進行線。タップ／ドラッグでシーク
    private var sunSeekBar: some View {
        GeometryReader { geo in
            let fraction: Double = player.duration > 0
                ? min(max(player.currentTime
                          / player.duration, 0), 1)
                : 0
            let filledWidth: CGFloat = geo.size.width
                * CGFloat(fraction)
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(height: 1)
                Rectangle()
                    .fill(glowColor.opacity(0.95))
                    .frame(width: filledWidth, height: 1.6)
                Circle()
                    .fill(Color.white)
                    .frame(width: 5, height: 5)
                    .shadow(color: glowColor, radius: 5)
                    .offset(x: filledWidth - 2.5)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        guard player.duration > 0
                        else { return }
                        let ratio: CGFloat = min(max(
                            value.location.x / geo.size.width,
                            0), 1)
                        player.seek(
                            to: player.duration
                                * Double(ratio))
                    })
        }
        .frame(height: 28)
    }

    private func sunControlLabel(
        _ text: String, active: Bool,
        size: CGFloat = 12.5,
        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            spaceLabel(text, size: size,
                       opacity: active ? 0.95 : 0.45)
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
    }

    /// 現在の歌詞行（同期歌詞は時刻で、プレーンは
    /// 先頭行だけを注記として出す）
    private var currentLyricLine: String? {
        guard let track,
              let lyrics = lyricsState.lyricsCache[track.id]
        else { return nil }
        if !lyrics.lines.isEmpty {
            let offset =
                lyricsState.lyricsOffsets[track.id] ?? 0
            let time = player.currentTime + offset
            return lyrics.lines.last { $0.time <= time }?.text
        }
        return lyrics.text
            .split(separator: "\n")
            .first { !$0.trimmingCharacters(
                in: .whitespaces).isEmpty }
            .map(String.init)
    }

    // MARK: - 近接表示（衛星・曲の星・ラベル）

    /// 衛星1つ分。プレイリスト／棚／設定を天体として
    /// 惑星の周りを周回させる
    private struct SpaceMoon: Identifiable {
        var id: String
        var title: String
        var subtitle: String
        /// 直接持っている曲（棚・オフライン等）。
        /// nilならbrowseItemを開いて取得する
        var tracks: [MusicItem]?
        var browseItem: MusicItem?
        var sourceBrowseID: String?
        /// 設定衛星のID（土星のみ）
        var settingID: String?
    }

    private static let jupiterMoonNames = [
        "イオ", "エウロパ", "ガニメデ", "カリスト",
        "アマルテア", "ヒマリア", "エララ", "パシファエ",
        "シノペ", "リシテア", "カルメ", "アナンケ",
    ]
    private static let saturnMoonNames = [
        "タイタン", "レア", "イアペトゥス", "ディオネ",
        "テティス", "エンケラドゥス", "ミマス",
        "ヒュペリオン",
    ]
    private static let moonPalette: [(Color, Color)] = [
        (Color(red: 0.90, green: 0.92, blue: 0.95),
         Color(red: 0.35, green: 0.39, blue: 0.45)),
        (Color(red: 0.88, green: 0.80, blue: 0.68),
         Color(red: 0.43, green: 0.35, blue: 0.26)),
        (Color(red: 0.78, green: 0.84, blue: 0.92),
         Color(red: 0.29, green: 0.35, blue: 0.45)),
        (Color(red: 0.94, green: 0.88, blue: 0.76),
         Color(red: 0.48, green: 0.41, blue: 0.29)),
    ]

    /// 地球の衛星＝ホーム棚。棚の中身がそのまま曲の星になる
    private var earthMoons: [SpaceMoon] {
        var seen = Set<String>()
        var moons: [SpaceMoon] = []
        for shelf in home.shelves + home.extraShelves {
            guard seen.insert(shelf.title).inserted,
                  !shelf.items.isEmpty else { continue }
            moons.append(SpaceMoon(
                id: "shelf-\(shelf.title)",
                title: shelf.title,
                subtitle: Lf("%@曲", "\(shelf.items.count)"),
                tracks: shelf.items,
                browseItem: nil, sourceBrowseID: nil,
                settingID: nil))
        }
        return moons
    }

    /// 木星の衛星＝いいね・オフライン・自分の
    /// プレイリスト・ライブラリ棚。実在の衛星名を添える
    private var jupiterMoons: [SpaceMoon] {
        var moons: [SpaceMoon] = []
        moons.append(SpaceMoon(
            id: "liked", title: L("いいねした曲"),
            subtitle: "", tracks: nil,
            browseItem: MusicItem(
                id: MusicCacheStore.likedBrowseID,
                title: L("いいねした曲"), subtitle: "",
                thumbnailURL: nil, videoID: nil,
                browseID: MusicCacheStore.likedBrowseID),
            sourceBrowseID: MusicCacheStore.likedBrowseID,
            settingID: nil))
        if !musicCache.items.isEmpty {
            // 曲一覧の変換は開いた時だけ行う
            // （毎フレーム全件変換しない）
            moons.append(SpaceMoon(
                id: "offline", title: L("オフライン"),
                subtitle: Lf("%@曲",
                             "\(musicCache.items.count)"),
                tracks: nil, browseItem: nil,
                sourceBrowseID: nil, settingID: nil))
        }
        for playlist in library.myPlaylists {
            moons.append(SpaceMoon(
                id: "playlist-\(playlist.id)",
                title: playlist.title,
                subtitle: playlist.videoCountText ?? "",
                tracks: nil,
                browseItem: MusicItem(
                    id: "VL\(playlist.id)",
                    title: playlist.title,
                    subtitle: playlist.videoCountText ?? "",
                    thumbnailURL: playlist.thumbnailURL,
                    videoID: nil,
                    browseID: "VL\(playlist.id)"),
                sourceBrowseID: "VL\(playlist.id)",
                settingID: nil))
        }
        for shelf in library.libraryShelves
        where !shelf.items.isEmpty {
            moons.append(SpaceMoon(
                id: "library-shelf-\(shelf.title)",
                title: shelf.title,
                subtitle: Lf("%@曲", "\(shelf.items.count)"),
                tracks: shelf.items, browseItem: nil,
                sourceBrowseID: nil, settingID: nil))
        }
        return moons.enumerated().map { index, moon in
            var moon = moon
            let name = Self.jupiterMoonNames[
                index % Self.jupiterMoonNames.count]
            moon.subtitle = moon.subtitle.isEmpty
                ? L(name) : "\(L(name)) · \(moon.subtitle)"
            return moon
        }
    }

    /// 土星の衛星＝主要設定だけ。細かい設定は通常モードで
    private var saturnMoons: [SpaceMoon] {
        let audioValue = audioQualitySetting == 0
            ? L("最高") : "\(audioQualitySetting)kbps"
        let rows: [(String, String, String)] = [
            ("exit", L("スペースモードを終了"), ""),
            ("audio", L("Music音質"), audioValue),
            ("offline", L("オフラインモード"),
             offlineModeSetting ? "ON" : "OFF"),
            ("crossfade", L("クロスフェード"),
             crossfadeSetting ? "ON" : "OFF"),
            ("gapless", L("ギャップレス再生"),
             gaplessSetting ? "ON" : "OFF"),
            ("artwork", L("アートワーク画質"),
             "\(artworkQualitySetting)px"),
        ]
        return rows.enumerated().map { index, row in
            let name = Self.saturnMoonNames[
                index % Self.saturnMoonNames.count]
            return SpaceMoon(
                id: "setting-\(row.0)", title: row.1,
                subtitle: row.2.isEmpty
                    ? L(name) : "\(L(name)) · \(row.2)",
                tracks: nil, browseItem: nil,
                sourceBrowseID: nil, settingID: row.0)
        }
    }

    private func moons(for planetID: String) -> [SpaceMoon] {
        switch planetID {
        case "earth": return earthMoons
        case "jupiter": return jupiterMoons
        case "saturn": return saturnMoons
        default: return []
        }
    }

    /// 惑星近接時の層。衛星／曲の星／検索を同じ空間に置く
    @ViewBuilder
    private func focusLayer(date: Date, camera: Camera,
                            size: CGSize) -> some View {
        if let focusedID, let spec = spec(for: focusedID),
           flight == nil {
            let center = screenPosition(
                world: planetPosition(
                    spec, days: simDays(at: date)),
                camera: camera, size: size)
            ZStack {
                if focusedID == "mars" {
                    searchLayer(center: center, size: size,
                                date: date)
                } else if let expanded {
                    trackStars(
                        items: expanded.items
                            ?? nav.openedTracks,
                        sourceBrowseID:
                            expanded.sourceBrowseID,
                        center: center, size: size,
                        loading: expanded.items == nil
                            && nav.isLoadingList)
                    expandedHeader(expanded.title)
                } else {
                    moonLayer(planetID: focusedID,
                              center: center, size: size,
                              date: date)
                }
            }
            .zIndex(5)
            .transition(.opacity)
        }
    }

    /// 展開中の見出しと衛星へ戻るラベル
    private func expandedHeader(_ title: String) -> some View {
        VStack {
            HStack(alignment: .top) {
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    spaceLabel(title, size: 14, weight: .bold)
                        .lineLimit(1)
                    Button {
                        expanded = nil
                        trackLayer = 0
                    } label: {
                        spaceLabel("← \(L("衛星へ戻る"))",
                                   size: 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("衛星へ戻る"))
                }
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.top, 54)
    }

    /// 衛星の周回表示。1層8衛星、多い分は層をめくる
    @ViewBuilder
    private func moonLayer(planetID: String,
                           center: CGPoint, size: CGSize,
                           date: Date) -> some View {
        let all = moons(for: planetID)
        let layerCount = max((all.count + 7) / 8, 1)
        let layer = min(moonLayer, layerCount - 1)
        let slice = Array(all.dropFirst(layer * 8).prefix(8))
        ZStack {
            // 衛星軌道の細い楕円
            Canvas { context, _ in
                drawMoonOrbits(context: &context,
                               count: slice.count,
                               center: center, size: size)
            }
            .allowsHitTesting(false)
            ForEach(Array(slice.enumerated()),
                    id: \.element.id) { index, moon in
                moonView(moon, index: index + layer * 8,
                         center: center, size: size,
                         date: date)
            }
            if all.isEmpty {
                spaceLabel(
                    planetID == "earth"
                        ? (home.isLoadingHome
                           ? L("取得中")
                           : home.homeError
                               ?? L("見つかりませんでした"))
                        : L("見つかりませんでした"),
                    size: 12.5, weight: .regular,
                    opacity: 0.65)
                    .position(x: size.width / 2,
                              y: size.height * 0.72)
            }
            if layerCount > 1 {
                layerPager(current: layer,
                           count: layerCount,
                           size: size) { moonLayer = $0 }
            }
        }
    }

    /// 衛星軌道の細い楕円
    private func drawMoonOrbits(
        context: inout GraphicsContext, count: Int,
        center: CGPoint, size: CGSize) {
        let color = Color.white.opacity(0.07)
        for index in 0..<count {
            let radius: CGFloat = moonRadius(index: index,
                                             size: size)
            let radiusY: CGFloat = radius * 0.62
            let rect = CGRect(x: center.x - radius,
                              y: center.y - radiusY,
                              width: radius * 2,
                              height: radiusY * 2)
            context.stroke(Path(ellipseIn: rect),
                           with: .color(color),
                           lineWidth: 0.7)
        }
    }

    private func moonRadius(index: Int,
                            size: CGSize) -> CGFloat {
        let base = min(size.width * 0.30, 128)
        return base + CGFloat(index % 3) * 34
    }

    private func moonView(_ moon: SpaceMoon, index: Int,
                          center: CGPoint, size: CGSize,
                          date: Date) -> some View {
        let radius = moonRadius(index: index % 8, size: size)
        // 外側ほど遅い周回（ケプラーの法則の雰囲気）
        let speed = reduceMotion
            ? 0 : 0.55 / Double(radius / 90)
        let angle = Double(index) * 2.39996
            + date.timeIntervalSinceReferenceDate * speed
                * 0.12
        let pos = CGPoint(
            x: center.x + cos(angle) * radius,
            y: center.y + sin(angle) * radius * 0.62)
        let depth = 0.78 + 0.22 * sin(angle)
        let diameter = CGFloat(21 * depth)
        let palette = Self.moonPalette[
            index % Self.moonPalette.count]
        let labelOnRight = pos.x < size.width * 0.52
        return Button {
            guard !dragSuppressed() else { return }
            openMoon(moon)
        } label: {
            HStack(spacing: 7) {
                if !labelOnRight {
                    moonLabel(moon, alignment: .trailing)
                    leaderLine()
                }
                ZStack {
                    Circle()
                        .fill(RadialGradient(
                            colors: [palette.0, palette.1],
                            center: UnitPoint(x: 0.34,
                                              y: 0.30),
                            startRadius: 1,
                            endRadius: diameter * 0.72))
                    SpacePlanetShade(glowColor: palette.0)
                }
                .frame(width: diameter, height: diameter)
                .drawingGroup()
                if labelOnRight {
                    leaderLine()
                    moonLabel(moon, alignment: .leading)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(pos)
        .opacity(0.55 + 0.45 * depth)
        .zIndex(sin(angle) > 0 ? 3 : 1)
        .accessibilityLabel(
            "\(moon.title)、\(moon.subtitle)")
    }

    private func moonLabel(_ moon: SpaceMoon,
                           alignment: HorizontalAlignment)
        -> some View {
        VStack(alignment: alignment, spacing: 0) {
            spaceLabel(moon.title, size: 12.5,
                       weight: .semibold)
                .lineLimit(1)
            if !moon.subtitle.isEmpty {
                spaceLabel(moon.subtitle, size: 10,
                           weight: .regular, opacity: 0.58)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 132,
               alignment: alignment == .leading
                   ? .leading : .trailing)
    }

    private func leaderLine() -> some View {
        Rectangle()
            .fill(Color(red: 0.75, green: 0.82, blue: 1.0)
                .opacity(0.5))
            .frame(width: 18, height: 1)
    }

    private func openMoon(_ moon: SpaceMoon) {
        if let settingID = moon.settingID {
            applySetting(settingID)
            return
        }
        trackLayer = 0
        if moon.id == "offline" {
            let tracks = musicCache.items.map { item in
                MusicItem(
                    id: item.id, title: item.title,
                    subtitle: item.artist,
                    thumbnailURL: item.thumbnailURL,
                    videoID: item.id, browseID: nil,
                    durationText: item.durationSeconds.map {
                        "\($0 / 60):"
                        + String(format: "%02d", $0 % 60)
                    })
            }
            expanded = ExpandedList(
                title: moon.title, items: tracks,
                sourceBrowseID: nil)
        } else if let tracks = moon.tracks {
            expanded = ExpandedList(
                title: moon.title, items: tracks,
                sourceBrowseID: moon.sourceBrowseID)
        } else if let item = moon.browseItem {
            expanded = ExpandedList(
                title: moon.title, items: nil,
                sourceBrowseID: moon.sourceBrowseID)
            queueState.spaceOpenListRequest =
                SpaceOpenListRequest(item: item)
        }
    }

    private func applySetting(_ settingID: String) {
        switch settingID {
        case "exit":
            onRequestSpaceModeOff()
        case "audio":
            let options = [0, 256, 128, 64]
            let next = options[
                ((options.firstIndex(
                    of: audioQualitySetting) ?? 0) + 1)
                    % options.count]
            audioQualitySetting = next
            Settings.musicAudioQualityKbps = next
        case "offline":
            offlineModeSetting.toggle()
            Settings.offlineModeEnabled =
                offlineModeSetting
        case "crossfade":
            crossfadeSetting.toggle()
        case "gapless":
            gaplessSetting.toggle()
        case "artwork":
            let options = [256, 544, 720, 1080]
            artworkQualitySetting = options[
                ((options.firstIndex(
                    of: artworkQualitySetting) ?? 2) + 1)
                    % options.count]
        default:
            break
        }
    }

    /// 層めくりラベル（曲の星・衛星共通）
    private func layerPager(current: Int, count: Int,
                            size: CGSize,
                            onChange: @escaping (Int) -> Void)
        -> some View {
        HStack(spacing: 30) {
            Button {
                onChange(max(current - 1, 0))
            } label: {
                spaceLabel("← \(L("前の層"))", size: 12,
                           opacity: current > 0 ? 0.9 : 0.3)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(current == 0)
            spaceLabel("\(current + 1) / \(count)",
                       size: 11, weight: .regular,
                       opacity: 0.55)
            Button {
                onChange(min(current + 1, count - 1))
            } label: {
                spaceLabel("\(L("次の層")) →", size: 12,
                           opacity: current < count - 1
                               ? 0.9 : 0.3)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(current >= count - 1)
        }
        .position(x: size.width / 2,
                  y: size.height - 44)
    }

    /// 曲の星。1層24曲を惑星の周りに散らし、星の
    /// 明るさで状態を表す（再生中=最輝＋回折、
    /// キャッシュ済み=暖色、いいね=僅かに赤み）
    @ViewBuilder
    private func trackStars(items: [MusicItem],
                            sourceBrowseID: String?,
                            center: CGPoint, size: CGSize,
                            loading: Bool) -> some View {
        let layerCount = max((items.count + 23) / 24, 1)
        let layer = min(trackLayer, layerCount - 1)
        let slice = Array(items.dropFirst(layer * 24)
            .prefix(24))
        ZStack {
            Canvas { context, _ in
                drawTrackStars(context: &context, slice: slice,
                               center: center, size: size)
            }
            .allowsHitTesting(false)
            ForEach(Array(slice.enumerated()),
                    id: \.offset) { index, item in
                starLabel(item, index: index,
                          items: items,
                          sourceBrowseID: sourceBrowseID,
                          center: center, size: size)
            }
            if items.isEmpty {
                spaceLabel(
                    loading ? L("取得中")
                        : L("見つかりませんでした"),
                    size: 12.5, weight: .regular,
                    opacity: 0.65)
                    .position(x: size.width / 2,
                              y: size.height * 0.72)
            }
            if layerCount > 1 {
                layerPager(current: layer,
                           count: layerCount,
                           size: size) { trackLayer = $0 }
            }
        }
    }

    /// 曲の星の色（再生中=白、キャッシュ済み=暖色、
    /// いいね=僅かに赤み、それ以外=青白）
    private func trackStarColor(isCurrent: Bool,
                                cached: Bool,
                                liked: Bool) -> Color {
        if isCurrent { return .white }
        if cached {
            return Color(red: 1.0, green: 0.85, blue: 0.62)
        }
        if liked {
            return Color(red: 1.0, green: 0.78, blue: 0.80)
        }
        return Color(red: 0.88, green: 0.92, blue: 1.0)
    }

    /// 曲の星とグローの描画。最輝星（再生中）だけ
    /// 回折スパイクを付ける
    private func drawTrackStars(
        context: inout GraphicsContext,
        slice: [MusicItem], center: CGPoint,
        size: CGSize) {
        for (index, item) in slice.enumerated() {
            let pos: CGPoint = starPosition(index: index,
                                            center: center,
                                            size: size)
            let isCurrent: Bool = item.videoID != nil
                && item.videoID == track?.id
            let cached: Bool = item.videoID.map {
                musicCache.isCached($0)
            } ?? false
            let liked: Bool = item.videoID.map {
                queueState.likedIDs.contains($0)
            } ?? false
            let color: Color = trackStarColor(
                isCurrent: isCurrent, cached: cached,
                liked: liked)
            let radius: CGFloat
            if isCurrent {
                radius = 4.6
            } else if item.videoID == nil {
                radius = 3.4
            } else {
                radius = 2.6
            }
            let glowRadius: CGFloat = radius * 3.2
            let glow = CGRect(x: pos.x - glowRadius,
                              y: pos.y - glowRadius,
                              width: glowRadius * 2,
                              height: glowRadius * 2)
            let glowOpacity: Double = isCurrent ? 0.34 : 0.16
            context.fill(
                Path(ellipseIn: glow),
                with: .color(color.opacity(glowOpacity)))
            let rect = CGRect(x: pos.x - radius,
                              y: pos.y - radius,
                              width: radius * 2,
                              height: radius * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(color))
            if isCurrent {
                drawDiffractionSpikes(context: &context,
                                      pos: pos)
            }
        }
    }

    /// 最輝星の回折スパイク（十字）
    private func drawDiffractionSpikes(
        context: inout GraphicsContext, pos: CGPoint) {
        let color = Color.white.opacity(0.55)
        for angle in [0.0, Double.pi / 2] {
            let dx: CGFloat = cos(angle) * 17
            let dy: CGFloat = sin(angle) * 17
            var ray = Path()
            ray.move(to: CGPoint(x: pos.x - dx,
                                 y: pos.y - dy))
            ray.addLine(to: CGPoint(x: pos.x + dx,
                                    y: pos.y + dy))
            context.stroke(ray, with: .color(color),
                           lineWidth: 1)
        }
    }

    private func starPosition(index: Int, center: CGPoint,
                              size: CGSize) -> CGPoint {
        let angle = Double(index) * 2.39996 + 0.6
        let ring = Double(index % 3)
        let radiusX = min(size.width * 0.30, 118)
            + CGFloat(ring) * 36
        return CGPoint(
            x: center.x + cos(angle) * radiusX,
            y: center.y + sin(angle) * radiusX * 1.28)
    }

    private func starLabel(_ item: MusicItem, index: Int,
                           items: [MusicItem],
                           sourceBrowseID: String?,
                           center: CGPoint, size: CGSize)
        -> some View {
        let pos = starPosition(index: index, center: center,
                               size: size)
        let labelOnRight = pos.x < size.width * 0.52
        let isCurrent = item.videoID != nil
            && item.videoID == track?.id
        return Button {
            guard !dragSuppressed() else { return }
            openStar(item, items: items,
                     sourceBrowseID: sourceBrowseID)
        } label: {
            HStack(spacing: 6) {
                if !labelOnRight {
                    starText(item, isCurrent: isCurrent,
                             alignment: .trailing)
                    leaderLine()
                }
                Color.clear
                    .frame(width: 12, height: 12)
                if labelOnRight {
                    leaderLine()
                    starText(item, isCurrent: isCurrent,
                             alignment: .leading)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(pos)
        .accessibilityLabel(
            "\(item.title)、\(item.subtitle)")
    }

    private func starText(_ item: MusicItem,
                          isCurrent: Bool,
                          alignment: HorizontalAlignment)
        -> some View {
        VStack(alignment: alignment, spacing: 0) {
            spaceLabel(item.title, size: 11.5,
                       weight: isCurrent ? .bold : .medium,
                       opacity: isCurrent ? 1 : 0.88)
                .lineLimit(1)
            if !item.subtitle.isEmpty {
                spaceLabel(item.subtitle, size: 9.5,
                           weight: .regular, opacity: 0.52)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 124,
               alignment: alignment == .leading
                   ? .leading : .trailing)
    }

    private func openStar(_ item: MusicItem,
                          items: [MusicItem],
                          sourceBrowseID: String?) {
        if item.videoID != nil {
            let songs = items.filter { $0.videoID != nil }
            let start = songs.firstIndex {
                $0.id == item.id
            } ?? 0
            queueState.spacePlayRequest = SpacePlayRequest(
                items: songs.isEmpty ? [item] : songs,
                startAt: start,
                sourceBrowseID: sourceBrowseID)
        } else if item.browseID != nil {
            trackLayer = 0
            expanded = ExpandedList(
                title: item.title, items: nil,
                sourceBrowseID: item.browseID)
            queueState.spaceOpenListRequest =
                SpaceOpenListRequest(item: item)
        }
    }

    /// 火星近接時の検索。入力欄は下線だけ、候補・履歴は
    /// ラベル、結果は曲の星として現れる
    @ViewBuilder
    private func searchLayer(center: CGPoint, size: CGSize,
                             date: Date) -> some View {
        ZStack {
            VStack(spacing: 8) {
                TextField(L("曲名・アーティスト"),
                          text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .tint(.white)
                    .submitLabel(.search)
                    .focused($searchFieldFocused)
                    .onSubmit {
                        queueState.spaceSearchRequest =
                            SpaceSearchRequest(
                                query: searchText,
                                submit: true)
                    }
                    .onChange(of: searchText) { _, text in
                        queueState.spaceSearchRequest =
                            SpaceSearchRequest(
                                query: text, submit: false)
                    }
                    .frame(width: 250)
                Rectangle()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: 250, height: 1)
            }
            .position(x: size.width / 2,
                      y: center.y + 96)
            .zIndex(6)
            if let expanded {
                trackStars(
                    items: expanded.items ?? nav.openedTracks,
                    sourceBrowseID: expanded.sourceBrowseID,
                    center: center, size: size,
                    loading: expanded.items == nil
                        && nav.isLoadingList)
                expandedHeader(expanded.title)
            } else if search.suggestionsActive {
                searchTerms(size: size)
            } else if !search.searchResults.isEmpty {
                trackStars(items: search.searchResults,
                           sourceBrowseID: nil,
                           center: center, size: size,
                           loading: search.isSearching)
            } else {
                searchTerms(size: size)
            }
        }
        .onAppear {
            searchText = search.query
            searchFieldFocused = true
        }
    }

    /// 候補・履歴のラベル列
    private func searchTerms(size: CGSize) -> some View {
        let terms = search.suggestionsActive
            ? search.searchSuggestions
            : search.musicSearchHistory
        return VStack(alignment: .leading, spacing: 4) {
            if search.isSearching {
                spaceLabel(L("取得中"), size: 12,
                           weight: .regular, opacity: 0.6)
            } else if let error = search.searchError {
                spaceLabel(error, size: 12,
                           weight: .regular, opacity: 0.6)
                    .lineLimit(2)
            } else if !terms.isEmpty {
                spaceLabel(
                    search.suggestionsActive
                        ? L("候補") : L("検索履歴"),
                    size: 10.5, weight: .regular,
                    opacity: 0.5)
                    .padding(.bottom, 4)
                ForEach(Array(terms.prefix(8).enumerated()),
                        id: \.offset) { _, term in
                    Button {
                        searchText = term
                        queueState.spaceSearchRequest =
                            SpaceSearchRequest(
                                query: term, submit: true)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color.white
                                    .opacity(0.75))
                                .frame(width: 4, height: 4)
                            spaceLabel(term, size: 13,
                                       weight: .regular)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(term)
                }
            }
        }
        .frame(width: 250, alignment: .leading)
        .position(x: size.width / 2,
                  y: size.height * 0.74)
    }

    // MARK: - 飛行・離脱

    private func fly(to id: String) {
        // 検索キーボードを出したまま移動しない
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
        panVelocity = .zero
        zoomVelocity = 0
        expanded = nil
        trackLayer = 0
        moonLayer = 0
        if reduceMotion {
            flight = nil
            arrive(at: id)
            return
        }
        let targetZoom = id == "sun"
            ? 2.2 : (spec(for: id)?.focusZoom ?? 1)
        let distance = hypot(effectiveCenter.x,
                             effectiveCenter.y)
        flight = Flight(
            targetID: id,
            startCenter: effectiveCenter,
            startZoom: effectiveZoom,
            startDate: Date(),
            duration: 0.95
                + min(1.1, abs(log(targetZoom
                                   / effectiveZoom)) * 0.45
                      + distance * 0.05))
        focusedID = nil
        if focusedSystem != nil {
            focusedSystem = nil
        }
    }

    private func arrive(at id: String) {
        focusedID = id
        flight = nil
        expanded = nil
        trackLayer = 0
        moonLayer = 0
        if let system = spec(for: id)?.systemIndex {
            // 取得トリガー用に星系を同期する
            // （土星・太陽は星系なし）
            focusedSystem = system
        }
        if id == "sun", let track {
            queueState.spaceLyricsRequest =
                SpaceLyricsRequest(trackID: track.id)
        }
    }

    /// 全体表示へ飛んで帰る
    private func departHome() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
        panVelocity = .zero
        zoomVelocity = 0
        expanded = nil
        focusedID = nil
        if focusedSystem != nil {
            focusedSystem = nil
        }
        if reduceMotion {
            flight = nil
            camCenter = .zero
            camZoom = Self.overviewZoom
            return
        }
        flight = Flight(
            targetID: nil,
            startCenter: effectiveCenter,
            startZoom: effectiveZoom,
            startDate: Date(),
            duration: 1.05
                + min(0.9, abs(log(Self.overviewZoom
                                   / effectiveZoom)) * 0.4))
    }

    /// ピンチアウトで追従を離れ、自由航行に戻る
    private func detachFromFocus() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
        expanded = nil
        focusedID = nil
        if focusedSystem != nil {
            focusedSystem = nil
        }
        camCenter = effectiveCenter
        camZoom = effectiveZoom
    }

    private func dragSuppressed() -> Bool {
        lastDragDistance > 10
            && Date().timeIntervalSince(lastDragEndedAt) < 0.35
    }

    // MARK: - ジェスチャ

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                if dragStartCenter == nil {
                    // 飛行・追従中のドラッグは自由航行へ
                    if flight != nil {
                        flight = nil
                        camCenter = effectiveCenter
                        camZoom = effectiveZoom
                    } else if focusedID != nil {
                        // 追従中の空間ドラッグは受け付けない
                        // （衛星・星のタップと競合しない
                        // よう、離脱はピンチアウトと戻る
                        // ラベルに寄せる）
                        dragStartCenter = camCenter
                        return
                    }
                    dragStartCenter = camCenter
                    panVelocity = .zero
                }
                guard focusedID == nil,
                      let start = dragStartCenter else {
                    return
                }
                let scale = scalePoints(zoom: camZoom,
                                        size: size)
                camCenter = CGPoint(
                    x: start.x
                        - value.translation.width / scale,
                    y: start.y
                        - value.translation.height
                            / (scale * Self.tilt))
                lastDragDistance = hypot(
                    value.translation.width,
                    value.translation.height)
            }
            .onEnded { value in
                lastDragEndedAt = Date()
                defer { dragStartCenter = nil }
                guard focusedID == nil, !reduceMotion else {
                    return
                }
                // 指の速度を慣性へ引き継ぐ（AU/秒）
                let scale = scalePoints(zoom: camZoom,
                                        size: size)
                panVelocity = CGVector(
                    dx: -value.velocity.width / scale,
                    dy: -value.velocity.height
                        / (scale * Self.tilt))
                // 速すぎる慣性は抑える
                let speed = hypot(panVelocity.dx,
                                  panVelocity.dy)
                if speed > 6 {
                    panVelocity.dx *= 6 / speed
                    panVelocity.dy *= 6 / speed
                }
            }
    }

    private var pinchGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if pinchStartZoom == nil {
                    if flight != nil {
                        flight = nil
                        camCenter = effectiveCenter
                        camZoom = effectiveZoom
                    }
                    pinchStartZoom = focusedID != nil
                        ? effectiveZoom : camZoom
                    pinchLastValue = 1
                    pinchLastAt = Date()
                    zoomVelocity = 0
                }
                guard let startZoom = pinchStartZoom else {
                    return
                }
                let newZoom = min(max(startZoom * Double(value),
                                      0.55), 14)
                let now = Date()
                let dt = max(now.timeIntervalSince(
                    pinchLastAt), 0.001)
                if value > 0, pinchLastValue > 0 {
                    zoomVelocity = Double(
                        log(value / pinchLastValue)) / dt
                }
                pinchLastValue = value
                pinchLastAt = now
                if let focusedID {
                    // 追従中に十分引いたら離脱して
                    // 自由航行へ（ズームはそのまま継続）
                    let focusZoom = focusedID == "sun"
                        ? 2.2
                        : (spec(for: focusedID)?.focusZoom
                           ?? 1)
                    if newZoom < focusZoom * 0.55 {
                        detachFromFocus()
                        camZoom = newZoom
                        pinchStartZoom = newZoom / Double(value)
                    }
                } else {
                    camZoom = newZoom
                }
            }
            .onEnded { _ in
                pinchStartZoom = nil
                if reduceMotion || focusedID != nil {
                    zoomVelocity = 0
                } else {
                    zoomVelocity = min(max(zoomVelocity,
                                           -2.2), 2.2)
                }
            }
    }

    // MARK: - 毎フレームの物理ステップ

    @State private var stepClock = Date()

    private func step(date: Date, size: CGSize) {
        let dt = min(max(date.timeIntervalSince(stepClock),
                         0), 0.1)
        stepClock = date
        let cam = camera(at: date, size: size)
        effectiveCenter = cam.center
        effectiveZoom = cam.zoom
        SpaceSceneState.shared.setCamera(
            offsetAU: cam.center, zoom: cam.zoom)
        refreshRecommendations()
        updateComet(date: date)
        // 飛行の到着判定
        if let flight,
           date.timeIntervalSince(flight.startDate)
               >= flight.duration {
            if let targetID = flight.targetID {
                arrive(at: targetID)
            } else {
                self.flight = nil
                camCenter = .zero
                camZoom = Self.overviewZoom
            }
            return
        }
        // 慣性（自由航行中のみ）
        guard flight == nil, focusedID == nil,
              !reduceMotion, dt > 0 else {
            return
        }
        if hypot(panVelocity.dx, panVelocity.dy) > 0.001 {
            camCenter.x += panVelocity.dx * CGFloat(dt)
            camCenter.y += panVelocity.dy * CGFloat(dt)
            let decay = CGFloat(exp(-dt * 1.6))
            panVelocity.dx *= decay
            panVelocity.dy *= decay
        }
        if abs(zoomVelocity) > 0.001 {
            camZoom = min(max(
                camZoom * exp(zoomVelocity * dt),
                0.55), 14)
            zoomVelocity *= exp(-dt * 2.2)
        }
        // 太陽から離れすぎない（土星軌道の少し外まで）
        let distance = hypot(camCenter.x, camCenter.y)
        if distance > 14 {
            camCenter.x *= 14 / distance
            camCenter.y *= 14 / distance
            panVelocity = .zero
        }
    }

    /// おすすめ曲はホーム棚の既存データから取る
    /// （追加通信なし）。棚の世代が変わった時だけ
    /// 作り直す
    private func refreshRecommendations() {
        guard home.shelvesVersion
                != recommendationsVersion else {
            return
        }
        recommendationsVersion = home.shelvesVersion
        var seen = Set<String>()
        var items: [MusicItem] = []
        for shelf in home.shelves + home.extraShelves {
            for item in shelf.items
            where item.videoID != nil
                && item.videoID != track?.id {
                if seen.insert(item.id).inserted {
                    items.append(item)
                }
            }
        }
        recommendations = Array(items.prefix(40))
    }

    /// 彗星の出現管理。自由航行中だけ、控えめな
    /// 頻度（横切り8秒、間隔16〜30秒）で流す。
    /// データが無い時・Reduce Motion時は出さない
    private func updateComet(date: Date) {
        if cometItem != nil {
            if date.timeIntervalSince(cometStart) > 8 {
                self.cometItem = nil
                nextCometAt = date.addingTimeInterval(
                    Double.random(in: 16...30))
            }
            return
        }
        guard !reduceMotion, focusedID == nil,
              flight == nil, !state.sheetCovering,
              nowPlaying.nowPlayingProgress < 0.5,
              !recommendations.isEmpty,
              date >= nextCometAt else {
            return
        }
        cometItem = recommendations.randomElement()
        cometStart = date
        cometFromLeft = Bool.random()
    }
}
