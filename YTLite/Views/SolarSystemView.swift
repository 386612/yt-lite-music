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
/// 惑星に近づくとその星系の中身が浮遊パネルとして
/// 現れる（パネル自体はRootView側が重ねる）
struct SolarSystemView: View {
    @ObservedObject var session: PlaybackSession
    @ObservedObject private var player: PlayerController
    @ObservedObject private var chrome: MusicChromeState
    @ObservedObject private var waveform: MusicWaveformState
    @ObservedObject private var home: MusicHomeState
    @ObservedObject private var queueState: MusicQueueState
    @ObservedObject private var nowPlaying: MusicNowPlayingState
    let state: MusicState
    /// 星系パネル表示中の星系（0=ホーム 1=探す
    /// 2=ライブラリ）。到着で入り、離脱でnilに戻る。
    /// Root側の「宇宙へ戻る」でもnilにできる
    @Binding var focusedSystem: Int?
    let onOpenSettings: () -> Void
    let onOpenNowPlaying: () -> Void

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    init(session: PlaybackSession, state: MusicState,
         focusedSystem: Binding<Int?>,
         onOpenSettings: @escaping () -> Void,
         onOpenNowPlaying: @escaping () -> Void) {
        self.session = session
        _player = ObservedObject(
            wrappedValue: session.player)
        _chrome = ObservedObject(wrappedValue: state.chrome)
        _waveform = ObservedObject(
            wrappedValue: state.waveform)
        _home = ObservedObject(wrappedValue: state.home)
        _queueState = ObservedObject(
            wrappedValue: state.queueState)
        _nowPlaying = ObservedObject(
            wrappedValue: state.nowPlaying)
        self.state = state
        _focusedSystem = focusedSystem
        self.onOpenSettings = onOpenSettings
        self.onOpenNowPlaying = onOpenNowPlaying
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

    // MARK: - シミュレーション状態

    @State private var simEpoch = Date()
    @State private var simOffsetDays: Double = 0
    @State private var simPausedAt: Date?
    /// カメラ中心（AU、yは画面下向き）とズーム
    @State private var camCenter = CGPoint.zero
    @State private var camZoom: Double = 1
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
    /// 張り付く（パネル表示中は惑星が画面上部に
    /// 来るよう中心をずらす）
    private func camera(at date: Date, size: CGSize)
        -> Camera {
        let days = simDays(at: date)
        if let flight {
            let raw = date.timeIntervalSince(flight.startDate)
                / flight.duration
            let t = min(max(raw, 0), 1)
            let eased = t * t * (3 - 2 * t)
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
            return Camera(center: .zero, zoom: 1)
        }
        return focusCamera(id: targetID, days: days,
                           size: size)
    }

    private func focusCamera(id: String, days: Double,
                             size: CGSize) -> Camera {
        if id == "sun" {
            return Camera(center: CGPoint(x: 0, y: 0.35),
                          zoom: 2.2)
        }
        guard let spec = spec(for: id) else {
            return Camera(center: .zero, zoom: 1)
        }
        var center = planetPosition(spec, days: days)
        if spec.systemIndex != nil {
            // パネルが下を占めるため、惑星を画面の
            // 上寄り（高さの26%）に置く
            let scale = scalePoints(zoom: spec.focusZoom,
                                    size: size)
            center.y += (0.50 - 0.26) * size.height
                / (scale * Self.tilt)
        }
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
        .onChange(of: focusedSystem) { _, newValue in
            // Root側の「宇宙へ戻る」でパネルが閉じたら
            // 全体表示へ飛んで帰る（自分で離脱した場合は
            // focusedIDが既にnilなので何もしない）
            if newValue == nil, let focusedID,
               spec(for: focusedID)?.systemIndex != nil {
                departHome()
            }
        }
    }

    /// 星空背景。カメラ位置を渡して視差を付ける。
    /// パネル表示中・シート表示中は描かない
    /// （最後のフレームが残る）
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
        let days = simDays(at: date)
        let scale = scalePoints(zoom: camera.zoom, size: size)
        let sunPos = screenPosition(world: .zero,
                                    camera: camera, size: size)
        let bass = bassLevel(at: date)
        return Canvas { context, canvasSize in
            // 軌道リング（実物比のAU半径、傾きで楕円に）
            for spec in Self.planets {
                let radiusX = CGFloat(spec.au) * scale
                guard radiusX < 6000 else { continue }
                let rect = CGRect(
                    x: sunPos.x - radiusX,
                    y: sunPos.y - radiusX * Self.tilt,
                    width: radiusX * 2,
                    height: radiusX * Self.tilt * 2)
                let focused = focusedID == spec.id
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(Color(
                        red: 0.65, green: 0.76, blue: 1.0)
                        .opacity(focused ? 0.34 : 0.15)),
                    lineWidth: focused ? 1.1 : 0.7)
            }
            // いいね星座: いいねした曲の数だけ星が
            // 土星軌道の外側（11.8AU）の環に並び、
            // 線で結ばれる。全体表示でだけ見える
            let likedCount = min(queueState.likedIDs.count, 36)
            if likedCount >= 3, camera.zoom < 1.8 {
                let alpha = 0.55
                    * min(max((1.8 - camera.zoom) / 0.8, 0), 1)
                var points: [CGPoint] = []
                for index in 0..<likedCount {
                    let jitter = sin(Double(index) * 12.9898)
                        * 0.35
                    let angle = Double(index)
                        / Double(likedCount) * 2 * Double.pi
                        + jitter * 0.12
                    let radius = 11.8 + jitter
                    points.append(screenPosition(
                        world: CGPoint(x: cos(angle) * radius,
                                       y: sin(angle) * radius),
                        camera: camera, size: size))
                }
                var line = Path()
                line.move(to: points[0])
                for point in points.dropFirst() {
                    line.addLine(to: point)
                }
                line.closeSubpath()
                context.stroke(
                    line,
                    with: .color(Color.white
                        .opacity(alpha * 0.35)),
                    lineWidth: 0.7)
                for point in points {
                    let rect = CGRect(x: point.x - 1.6,
                                      y: point.y - 1.6,
                                      width: 3.2, height: 3.2)
                    context.fill(Path(ellipseIn: rect),
                                 with: .color(Color.white
                                     .opacity(alpha)))
                }
            }
            // キュー小惑星帯: キューの曲が火星と木星の
            // 間（2.35〜3.15AU、実在の小惑星帯）を
            // ケプラーの法則（周期∝半径^1.5）で周回する
            let queue = queueState.queue
            if !queue.isEmpty {
                for (index, _) in queue.prefix(28).enumerated() {
                    let pos = asteroidPosition(index: index,
                                               days: days)
                    let point = screenPosition(
                        world: pos, camera: camera, size: size)
                    guard point.x > -20, point.x < size.width + 20,
                          point.y > -20,
                          point.y < size.height + 20 else {
                        continue
                    }
                    let isCurrent = index == queueState.queueIndex
                    let radius: CGFloat = isCurrent ? 4.2 : 2.3
                    if isCurrent {
                        let glow = CGRect(
                            x: point.x - 9, y: point.y - 9,
                            width: 18, height: 18)
                        context.fill(
                            Path(ellipseIn: glow),
                            with: .color(glowColor.opacity(0.30)))
                    }
                    let rect = CGRect(
                        x: point.x - radius, y: point.y - radius,
                        width: radius * 2, height: radius * 2)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(isCurrent
                            ? Color.white
                            : Color(red: 0.85, green: 0.78,
                                    blue: 0.66)
                                .opacity(0.85)))
                }
            }
            // ビートの太陽フレア: 低音で中心（太陽）が
            // 炎の筋を噴く
            if track != nil, player.isPlaybackActive,
               bass > 0.06, !reduceMotion {
                let sunDiameter = sunDiameter(zoom: camera.zoom)
                for index in 0..<24 {
                    let angle = Double(index) / 24
                        * 2 * Double.pi
                        + date.timeIntervalSinceReferenceDate
                            * 0.15
                    let wobble = 0.6 + 0.4
                        * sin(Double(index) * 7.3
                              + date.timeIntervalSinceReferenceDate
                                  * 6)
                    let inner = sunDiameter * 0.52
                    let outer = inner + sunDiameter
                        * CGFloat(bass) * 0.85
                        * CGFloat(wobble)
                    var ray = Path()
                    ray.move(to: CGPoint(
                        x: sunPos.x + cos(angle) * inner,
                        y: sunPos.y + sin(angle) * inner))
                    ray.addLine(to: CGPoint(
                        x: sunPos.x + cos(angle) * outer,
                        y: sunPos.y + sin(angle) * outer))
                    context.stroke(
                        ray,
                        with: .color(glowColor.opacity(
                            Double(bass) * 0.55)),
                        lineWidth: 2.2)
                }
            }
        }
        .allowsHitTesting(false)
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
    /// パネル表示中は出さない
    @ViewBuilder
    private func asteroidTapTargets(date: Date,
                                    camera: Camera,
                                    size: CGSize) -> some View {
        if focusedID == nil, flight == nil,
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
        CGFloat(min(150, max(34, 54 * pow(zoom, 0.35))))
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
                    onOpenNowPlaying()
                } else {
                    fly(to: "earth")
                }
            } else {
                fly(to: "sun")
            }
        } label: {
            ZStack {
                SpacePlanetGlow(color: glowColor, opacity: 0.30,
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
                SpacePlanetShade(glowColor: glowColor)
                    .frame(width: diameter, height: diameter)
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
            track.map { "\($0.title)、\(L("再生画面を開く"))" }
                ?? L("再生中の曲がありません"))
    }

    // MARK: - 惑星

    private func planetDiameter(_ spec: PlanetSpec,
                                zoom: Double,
                                depth: Double) -> CGFloat {
        // 直径比は実物通り。絶対サイズは全体表示で
        // 地球が小さな点になる倍率にし、ズームでは
        // 視野に合わせて緩やかに育てる
        CGFloat(max(3, 8.5 * spec.diameterRatio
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
        let depthSin = world.y / spec.au
        let depth = 0.86 + 0.14 * depthSin
        let diameter = planetDiameter(spec, zoom: camera.zoom,
                                      depth: depth)
        let isFocused = focusedID == spec.id
        // マーカーは惑星の外側（太陽と反対方向）へ
        // ずらして置く。全体表示で地球・火星が太陽の
        // 円盤に重なっても読めて押せるように
        let sunPos = screenPosition(world: .zero,
                                    camera: camera, size: size)
        let outward = CGVector(dx: pos.x - sunPos.x,
                               dy: pos.y - sunPos.y)
        let outwardLength = max(hypot(outward.dx, outward.dy),
                                1)
        let markerOffset = diameter / 2 + 26
        let markerPos = CGPoint(
            x: pos.x + outward.dx / outwardLength
                * markerOffset,
            y: pos.y + outward.dy / outwardLength
                * markerOffset)
        let showMarker = !isFocused && diameter < 170
        return ZStack {
            Button {
                guard !dragSuppressed() else { return }
                if isFocused {
                    if spec.systemIndex == nil {
                        onOpenSettings()
                    }
                } else {
                    fly(to: spec.id)
                }
            } label: {
                ZStack {
                    SpacePlanetGlow(
                        color: spec.dark, opacity: 0.20,
                        diameter: diameter * 1.9)
                    if spec.kind == .saturn {
                        SaturnRingView(diameter: diameter)
                    }
                    ZStack {
                        GalaxyProceduralPlanet(
                            kind: spec.kind,
                            light: spec.light, dark: spec.dark,
                            diameter: diameter)
                        SpacePlanetShade(glowColor: spec.light)
                    }
                    .frame(width: diameter, height: diameter)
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
                Button {
                    guard !dragSuppressed() else { return }
                    fly(to: spec.id)
                } label: {
                    VStack(spacing: 0) {
                        Text(verbatim: L(spec.labelKey))
                            .font(.system(size: 11.5,
                                          weight: .bold))
                        Text(verbatim:
                            "\(L(spec.nameKey)) · "
                            + String(format: "%.2f AU",
                                     spec.au))
                            .font(.system(size: 9.5))
                            .foregroundColor(
                                .white.opacity(0.62))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(
                        red: 0.05, green: 0.06, blue: 0.16)
                        .opacity(0.55))
                    .clipShape(Capsule())
                    .overlay {
                        Capsule().stroke(
                            Color(red: 0.65, green: 0.75,
                                  blue: 1.0).opacity(0.55),
                            lineWidth: 0.8)
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .position(markerPos)
                .zIndex(4)
                .accessibilityLabel(
                    "\(L(spec.labelKey)) · \(L(spec.nameKey))")
            }
        }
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
                        // 尾は頭から離れるほど薄く細く
                        for segment in 0..<14 {
                            let t0 = Double(segment) / 14
                            let t1 = Double(segment + 1) / 14
                            let p0 = CGPoint(
                                x: pos.x + (tailPos.x - pos.x)
                                    * CGFloat(t0),
                                y: pos.y + (tailPos.y - pos.y)
                                    * CGFloat(t0))
                            let p1 = CGPoint(
                                x: pos.x + (tailPos.x - pos.x)
                                    * CGFloat(t1),
                                y: pos.y + (tailPos.y - pos.y)
                                    * CGFloat(t1))
                            var path = Path()
                            path.move(to: p0)
                            path.addLine(to: p1)
                            context.stroke(
                                path,
                                with: .color(glowColor.opacity(
                                    0.55 * (1 - t0))),
                                lineWidth: CGFloat(5 * (1 - t0) + 0.6))
                        }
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
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.45))
                        .clipShape(Capsule())
                        .overlay {
                            Capsule().stroke(
                                glowColor.opacity(0.55),
                                lineWidth: 0.9)
                        }
                        .contentShape(Capsule())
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

    // MARK: - HUD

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
                HStack {
                    if focusedID != nil || flight != nil {
                        Button {
                            departHome()
                        } label: {
                            Text(verbatim:
                                "← \(L("宇宙へ戻る"))")
                                .font(.system(
                                    size: 12.5,
                                    weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.black
                                    .opacity(0.38))
                                .clipShape(Capsule())
                                .overlay {
                                    Capsule().stroke(
                                        Color.white
                                            .opacity(0.35),
                                        lineWidth: 1)
                                }
                                .contentShape(Capsule())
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
                            Text(verbatim: L("全体表示"))
                                .font(.system(
                                    size: 12.5,
                                    weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.black
                                    .opacity(0.38))
                                .clipShape(Capsule())
                                .overlay {
                                    Capsule().stroke(
                                        Color.white
                                            .opacity(0.35),
                                        lineWidth: 1)
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            Spacer()
            if focusedID == "sun" {
                sunInfoCard
                    .padding(.horizontal, 18)
                    .padding(.bottom, 34)
            } else if focusedID == nil {
                VStack(spacing: 3) {
                    Text(verbatim: L(
                        "ピンチで航行 · 惑星タップで飛行"))
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.72))
                    Text(verbatim: hudSubline(years: years,
                                               camera: camera))
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.48))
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

    /// 太陽に追従中の曲情報カード
    private var sunInfoCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: track?.title
                     ?? L("再生中の曲がありません"))
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                Text(verbatim: track?.channelTitle
                     ?? L("惑星をタップして曲を探す"))
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.62))
                    .lineLimit(1)
            }
            Spacer()
            if track != nil {
                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaybackActive
                          ? "pause.fill" : "play.fill")
                        .font(.system(size: 19))
                        .frame(width: 52, height: 52)
                        .background(Color.white.opacity(0.13))
                        .clipShape(Circle())
                        .overlay {
                            Circle().stroke(
                                Color.white.opacity(0.38),
                                lineWidth: 1)
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    L(player.isPlaybackActive
                      ? "一時停止" : "再生"))
                Button {
                    onOpenNowPlaying()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 16,
                                      weight: .semibold))
                        .frame(width: 44, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("再生画面を開く"))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Color(red: 0.05, green: 0.06,
                          blue: 0.15).opacity(0.62))
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24).stroke(
                Color(red: 0.63, green: 0.73, blue: 1.0)
                    .opacity(0.35), lineWidth: 1)
        }
    }

    // MARK: - 飛行・離脱

    private func fly(to id: String) {
        // 検索キーボードを出したまま移動しない
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
        panVelocity = .zero
        zoomVelocity = 0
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
        if let spec = spec(for: id) {
            if let system = spec.systemIndex {
                focusedSystem = system
            } else {
                // 土星（設定）は到着で設定シートを開く
                onOpenSettings()
            }
        }
    }

    /// 全体表示へ飛んで帰る
    private func departHome() {
        panVelocity = .zero
        zoomVelocity = 0
        focusedID = nil
        if focusedSystem != nil {
            focusedSystem = nil
        }
        if reduceMotion {
            flight = nil
            camCenter = .zero
            camZoom = 1
            return
        }
        flight = Flight(
            targetID: nil,
            startCenter: effectiveCenter,
            startZoom: effectiveZoom,
            startDate: Date(),
            duration: 1.05
                + min(0.9, abs(log(1 / effectiveZoom)) * 0.4))
    }

    /// ピンチアウトで追従を離れ、自由航行に戻る
    private func detachFromFocus() {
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
                        // （パネルのスクロールと競合しない
                        // よう、離脱はピンチアウトと戻る
                        // ボタンに寄せる）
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
                camZoom = 1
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
