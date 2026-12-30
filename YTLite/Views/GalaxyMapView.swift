import SwiftUI
import UIKit

/// スペースモードの起点「銀河マップ」。
/// 中心に再生中の曲が惑星として浮かび、ホーム／探す／
/// ライブラリ／設定が周回軌道上の惑星として漂う。
/// タブバーは出さず、惑星タップでワープして各星系へ移る
/// （遷移の演出と画面切替はRootView側が担う）。
/// 背景の星空は各タブと同じSpaceBackgroundViewで、
/// 同じ宇宙が続いて見える
struct GalaxyMapView: View {
    @ObservedObject var session: PlaybackSession
    @ObservedObject private var player: PlayerController
    @ObservedObject private var chrome: MusicChromeState
    @ObservedObject private var waveform: MusicWaveformState
    let state: MusicState
    /// 銀河マップが表示中か。星系表示中も階層には残る
    /// ため、見えていない間は浮遊アニメーションと
    /// 脈動を止める（30fpsの再評価を続けない）
    var isVisible: Bool
    /// 星系（0=ホーム 1=探す 2=ライブラリ）へワープする
    let onSelectSystem: (Int) -> Void
    /// 設定シートを開く
    let onOpenSettings: () -> Void
    /// 再生画面を開く（中心惑星タップ）
    let onOpenNowPlaying: () -> Void

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    init(session: PlaybackSession, state: MusicState,
         isVisible: Bool,
         onSelectSystem: @escaping (Int) -> Void,
         onOpenSettings: @escaping () -> Void,
         onOpenNowPlaying: @escaping () -> Void) {
        self.session = session
        _player = ObservedObject(
            wrappedValue: session.player)
        _chrome = ObservedObject(wrappedValue: state.chrome)
        _waveform = ObservedObject(
            wrappedValue: state.waveform)
        self.state = state
        self.isVisible = isVisible
        self.onSelectSystem = onSelectSystem
        self.onOpenSettings = onOpenSettings
        self.onOpenNowPlaying = onOpenNowPlaying
    }

    /// 中心惑星に出す曲（Musicの曲だけ）
    private var track: VideoItem? {
        session.isMusicTrack ? session.currentVideo : nil
    }

    /// 惑星のグロー色。再生画面の波形色と同じく
    /// アートワーク代表色を明るくして使う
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

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // 基準幅390ptで設計し、端末幅に合わせて拡縮する
            let scale = min(max(size.width / 390, 0.82), 1.15)
            ZStack {
                spaceBackground
                orbitRings(size: size)
                header
                    .position(x: size.width / 2,
                              y: size.height * 0.085)
                centerPlanet(size: size, scale: scale)
                    .position(x: size.width / 2,
                              y: size.height * 0.50)
                orbitPlanets(size: size, scale: scale)
            }
        }
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
    }

    /// 星空背景。マップ表示中・再生画面未展開・前面の
    /// 時だけ描く（draw側でもproviderで読み直す）
    private var spaceBackground: some View {
        let musicState = state
        let provider: () -> Bool = {
            AppVisibility.isActive
                && musicState.nav.galaxyMapVisible
                && musicState.nowPlaying
                    .nowPlayingProgress < 0.5
                // 設定シート等に覆われている間は描かない
                // （最後のフレームが残る）
                && !musicState.sheetCovering
        }
        return ZStack {
            Color.black
            SpaceBackgroundView(
                isActive: provider(),
                fps: waveform.membraneFPS.rawValue,
                activeProvider: provider)
            // 中心惑星と文字が埋もれないよう軽く落とす
            Color.black.opacity(0.18)
            LinearGradient(
                colors: [.clear, .black.opacity(0.45)],
                startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var header: some View {
        VStack(spacing: 7) {
            Text(verbatim: "✦ SPACE MODE")
                .font(.system(size: 11, weight: .semibold))
                .tracking(3.4)
                .foregroundColor(
                    Color(red: 0.75, green: 0.79, blue: 1.0)
                        .opacity(0.9))
            Text(verbatim: L("銀河マップ"))
                .font(.system(size: 25, weight: .heavy))
                .shadow(color: Color(red: 0.45, green: 0.55,
                                     blue: 1.0).opacity(0.35),
                        radius: 10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("銀河マップ"))
    }

    /// 周回軌道の破線楕円（2本、傾けて重ねる）。
    /// 実写寄りのため細く薄く、色は白青のみ
    private func orbitRings(size: CGSize) -> some View {
        ZStack {
            Ellipse()
                .stroke(Color(red: 0.75, green: 0.82,
                              blue: 1.0).opacity(0.16),
                        style: StrokeStyle(
                            lineWidth: 0.7,
                            dash: [2, 7]))
                .frame(width: size.width * 0.74,
                       height: size.height * 0.34)
                .rotationEffect(.degrees(-14))
            Ellipse()
                .stroke(Color.white.opacity(0.10),
                        style: StrokeStyle(
                            lineWidth: 0.7,
                            dash: [2, 7]))
                .frame(width: size.width * 0.50,
                       height: size.height * 0.62)
                .rotationEffect(.degrees(18))
        }
        .position(x: size.width / 2, y: size.height * 0.52)
        .allowsHitTesting(false)
    }

    /// 中心惑星（再生中の曲）＋曲名＋再生ボタン
    private func centerPlanet(size: CGSize,
                              scale: CGFloat) -> some View {
        let diameter = min(size.width * 0.44, 196) * scale
        return VStack(spacing: 0) {
            Button {
                if track != nil {
                    onOpenNowPlaying()
                } else {
                    // 曲が無ければホーム星系へ誘導する
                    onSelectSystem(0)
                }
            } label: {
                ZStack {
                    // 外側グロー（blurなしの放射
                    // グラデーション）
                    // グローは大気のにじみ程度に控えめに。
                    // 中心惑星に土星風の輪は付けない
                    // （アートワーク惑星に輪があるのは
                    // 非現実的なため。輪は設定の土星
                    // だけに付ける）
                    SpacePlanetGlow(
                        color: glowColor, opacity: 0.20,
                        diameter: diameter * 1.9)
                    planetArtwork(diameter: diameter)
                    SpacePlanetShade(glowColor: glowColor)
                        .frame(width: diameter,
                               height: diameter)
                }
                .frame(width: diameter * 1.30,
                       height: diameter * 1.18)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .modifier(SpacePlanetPulseModifier(
                enabled: track != nil
                    && player.isPlaybackActive
                    && !reduceMotion
                    && isVisible
                    && !state.sheetCovering))
            .accessibilityLabel(
                track.map { "\($0.title)、\(L("再生画面を開く"))" }
                    ?? L("ホーム"))
            Text(verbatim: track?.title
                 ?? L("再生中の曲がありません"))
                .font(.system(size: 19, weight: .bold))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: size.width * 0.78)
                .padding(.top, 16)
                .shadow(color: .black.opacity(0.7),
                        radius: 8)
            Text(verbatim: track?.channelTitle
                 ?? L("惑星をタップして曲を探す"))
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.62))
                .lineLimit(1)
                .frame(maxWidth: size.width * 0.78)
                .padding(.top, 4)
            if track != nil {
                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Image(systemName: "play.fill")
                            .opacity(player.isPlaybackActive
                                     ? 0 : 1)
                            .scaleEffect(
                                player.isPlaybackActive
                                    ? 0.85 : 1)
                        Image(systemName: "pause.fill")
                            .opacity(player.isPlaybackActive
                                     ? 1 : 0)
                            .scaleEffect(
                                player.isPlaybackActive
                                    ? 1 : 0.85)
                    }
                    .font(.system(size: 21))
                    .foregroundColor(.white)
                    .frame(width: 58, height: 58)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Circle())
                    .overlay {
                        Circle().stroke(
                            Color.white.opacity(0.38),
                            lineWidth: 1)
                    }
                    .animation(.easeInOut(duration: 0.25),
                               value: player.isPlaybackActive)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(.top, 18)
                .accessibilityLabel(
                    L(player.isPlaybackActive
                      ? "一時停止" : "再生"))
            }
        }
    }

    /// 中心惑星のアートワーク（無ければ手続き惑星）
    @ViewBuilder
    private func planetArtwork(diameter: CGFloat) -> some View {
        if let track, let url = track.thumbnailURL {
            CachedImage(
                url: url.isFileURL
                    ? url
                    : MusicArtworkURL.transform(url,
                                                size: 720),
                maxPixelSize: 720, fadesIn: false)
                .frame(width: diameter, height: diameter)
                .clipped()
                .clipShape(Circle())
                .overlay {
                    Circle().stroke(
                        Color.white.opacity(0.22),
                        lineWidth: 0.8)
                }
        } else {
            GalaxyProceduralPlanet(
                kind: .jupiter,
                light: Color(red: 0.93, green: 0.82,
                             blue: 0.64),
                dark: Color(red: 0.52, green: 0.36,
                            blue: 0.22),
                diameter: diameter)
        }
    }

    /// 周回惑星4つ。浮遊はTimelineViewで位相をずらして
    /// ゆっくり漂わせる（Reduce Motion時は静止）
    private func orbitPlanets(size: CGSize,
                              scale: CGFloat) -> some View {
        TimelineView(
            .animation(minimumInterval: 1.0 / 30.0,
                       paused: reduceMotion
                           || !isVisible
                           || state.sheetCovering)
        ) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                // 大きさは実物比率（木星≫土星≫地球＞火星）
                // を圧縮して反映する。実比率のままでは
                // 地球・火星が点になるため、順序と大小感
                // だけ残し、タップ領域は別に確保する
                // ホーム＝地球
                orbitPlanet(
                    label: L("ホーム"),
                    planetName: L("地球"),
                    phase: 0.0, time: t,
                    kind: .earth,
                    light: Color(red: 0.45, green: 0.68,
                                 blue: 0.92),
                    dark: Color(red: 0.05, green: 0.22,
                                blue: 0.48),
                    diameter: 46 * scale, ring: false,
                    action: { onSelectSystem(0) })
                    .position(x: size.width * 0.16,
                              y: size.height * 0.33)
                // 探す＝火星
                orbitPlanet(
                    label: L("探す"),
                    planetName: L("火星"),
                    phase: 1.7, time: t,
                    kind: .mars,
                    light: Color(red: 0.88, green: 0.55,
                                 blue: 0.36),
                    dark: Color(red: 0.48, green: 0.22,
                                blue: 0.13),
                    diameter: 38 * scale, ring: false,
                    action: { onSelectSystem(1) })
                    .position(x: size.width * 0.85,
                              y: size.height * 0.29)
                // ライブラリ＝木星（大赤斑）
                orbitPlanet(
                    label: L("ライブラリ"),
                    planetName: L("木星"),
                    phase: 3.4, time: t,
                    kind: .jupiter,
                    light: Color(red: 0.92, green: 0.82,
                                 blue: 0.66),
                    dark: Color(red: 0.55, green: 0.40,
                                blue: 0.26),
                    diameter: 66 * scale, ring: false,
                    action: { onSelectSystem(2) })
                    .position(x: size.width * 0.82,
                              y: size.height * 0.75)
                // 設定＝土星（環）。環の横幅が本体の
                // 約2.3倍あるため、画面端で切れない
                // よう少し内側へ寄せる
                orbitPlanet(
                    label: L("設定"),
                    planetName: L("土星"),
                    phase: 5.1, time: t,
                    kind: .saturn,
                    light: Color(red: 0.90, green: 0.82,
                                 blue: 0.62),
                    dark: Color(red: 0.58, green: 0.48,
                                blue: 0.32),
                    diameter: 58 * scale, ring: true,
                    action: onOpenSettings)
                    .position(x: size.width * 0.20,
                              y: size.height * 0.77)
            }
        }
    }

    private func orbitPlanet(
        label: String, planetName: String,
        phase: Double, time: TimeInterval,
        kind: GalaxyPlanetKind,
        light: Color, dark: Color, diameter: CGFloat,
        ring: Bool, action: @escaping () -> Void
    ) -> some View {
        let floatY = reduceMotion
            ? 0 : sin(time * 0.85 + phase) * 7
        let floatX = reduceMotion
            ? 0 : cos(time * 0.62 + phase) * 3.5
        // 土星の環は外径が本体直径の約2.3倍。
        // 枠もそれに合わせて広げる
        let visualWidth = diameter * (ring ? 2.45 : 1.62)
        return Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    SpacePlanetGlow(
                        color: dark, opacity: 0.18,
                        diameter: diameter * 1.9)
                    if ring {
                        // 環の奥側半分は本体の後ろ
                        saturnRing(diameter: diameter)
                    }
                    // 惑星本体は静止画なので一度だけ
                    // ラスタライズし、浮遊はレイヤーの
                    // 移動だけで済ませる（模様のblurを
                    // 毎フレーム再計算しない）
                    ZStack {
                        GalaxyProceduralPlanet(
                            kind: kind,
                            light: light, dark: dark,
                            diameter: diameter)
                        SpacePlanetShade(glowColor: light)
                    }
                    .frame(width: diameter,
                           height: diameter)
                    .drawingGroup()
                    if ring {
                        // 環の手前半分は本体の前を通る
                        // （実写の見え方）。下半分だけ
                        // 残して重ねる
                        saturnRing(diameter: diameter)
                            .mask(alignment: .bottom) {
                                Rectangle()
                                    .frame(
                                        width: visualWidth,
                                        height: diameter
                                            * 0.36)
                            }
                    }
                }
                .frame(width: visualWidth,
                       height: diameter * 1.16)
                // 環とグローも含め全体を一度だけ
                // ラスタライズする（浮遊は移動だけ）
                .drawingGroup()
                // 機能名を主、惑星名を小さく添える
                VStack(spacing: 1) {
                    Text(verbatim: label)
                        .font(.system(size: 12,
                                      weight: .semibold))
                        .foregroundColor(
                            .white.opacity(0.94))
                    Text(verbatim: planetName)
                        .font(.system(size: 9.5))
                        .foregroundColor(
                            .white.opacity(0.60))
                }
                .shadow(color: Color(
                    red: 0.59, green: 0.71, blue: 1.0)
                    .opacity(0.45), radius: 8)
                .shadow(color: .black.opacity(0.8),
                        radius: 5)
            }
            // タップ判定は惑星より広めに取る。
            // 小さい地球・火星でも84pt以上を確保する
            .frame(width: max(visualWidth, 84),
                   height: diameter * 1.16 + 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: floatX, y: floatY)
        .accessibilityLabel("\(label) · \(planetName)")
    }

    /// 土星の環。氷粒の円盤をC環・B環・A環の
    /// 3帯で描き、B環とA環の間にカッシーニの
    /// 間隙（暗い隙間）を空ける。帯の半径比は
    /// 実物（土星半径比: C環1.24〜1.53、
    /// B環1.53〜1.95、間隙1.95〜2.03、
    /// A環2.03〜2.27）に合わせる。円を縦に
    /// 潰して描くことで、帯の太さも環面の
    /// 傾き（約16度）に合わせて圧縮される
    private func saturnRing(diameter: CGFloat)
        -> some View {
        // (帯の中心径/本体径, 帯の幅/本体径, 不透明度)
        let bands: [(CGFloat, CGFloat, Double)] = [
            (1.39, 0.15, 0.16),  // C環（淡い）
            (1.74, 0.21, 0.52),  // B環（最も明るい）
            (2.15, 0.12, 0.38),  // A環
        ]
        return ZStack {
            ForEach(bands, id: \.0) { band in
                Circle()
                    .stroke(LinearGradient(
                        colors: [
                            Color(red: 0.82, green: 0.78,
                                  blue: 0.68)
                                .opacity(band.2 * 0.55),
                            Color(red: 0.92, green: 0.88,
                                  blue: 0.78)
                                .opacity(band.2),
                            Color(red: 0.82, green: 0.78,
                                  blue: 0.68)
                                .opacity(band.2 * 0.55),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing),
                            lineWidth: diameter * band.1)
                    .frame(width: diameter * band.0,
                           height: diameter * band.0)
            }
        }
        .scaleEffect(x: 1, y: 0.28)
        .rotationEffect(.degrees(-16))
        // 圧縮・回転後の見た目に合わせた枠。
        // 手前半分のマスクはこの枠の下半分で切る
        .frame(width: diameter * 2.45,
               height: diameter * 0.72)
        .allowsHitTesting(false)
    }
}

/// 周回惑星の種類。太陽系の実在惑星で描き分ける
enum GalaxyPlanetKind {
    /// 地球（ホーム）
    case earth
    /// 火星（探す）
    case mars
    /// 木星（ライブラリ）
    case jupiter
    /// 土星（設定。環は呼び出し側で付ける）
    case saturn
}

/// 手続き生成の惑星。球面の明暗はSpacePlanetShadeが
/// 上から付けるため、ここでは表面の模様だけを描く。
/// 画像素材は使わず、実写で目立つ特徴（地球の大陸と
/// 雲、火星の暗い領域、木星の縞と大赤斑、土星の
/// 淡い縞）を低コントラストの図形で再現する
struct GalaxyProceduralPlanet: View {
    var kind: GalaxyPlanetKind
    var light: Color
    var dark: Color
    var diameter: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    stops: [
                        .init(color: light, location: 0),
                        .init(color: dark, location: 0.78),
                        .init(color: dark.opacity(0.9),
                              location: 1),
                    ],
                    center: UnitPoint(x: 0.34, y: 0.30),
                    startRadius: 0,
                    endRadius: diameter * 0.9))
            surface
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay {
            Circle().stroke(Color.white.opacity(0.14),
                            lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var surface: some View {
        switch kind {
        case .earth:
            earthSurface
        case .mars:
            marsSurface
        case .jupiter:
            jupiterSurface
        case .saturn:
            saturnSurface
        }
    }

    /// 地球: 青い海の上に緑〜茶の大陸の塊、
    /// 白い雲の帯と渦、極冠、薄い大気のリム
    private var earthSurface: some View {
        ZStack {
            // 大陸（塊を重ねて海岸線らしく）。
            // 緑と茶を混ぜ、低コントラストに
            ForEach(
                [(-0.24, -0.18, 0.42, 0.30, 0),
                 (-0.12, 0.16, 0.30, 0.36, 1),
                 (0.22, -0.24, 0.40, 0.26, 1),
                 (0.28, 0.08, 0.26, 0.30, 0),
                 (0.02, -0.02, 0.22, 0.18, 0)]
                    as [(CGFloat, CGFloat, CGFloat,
                         CGFloat, Int)],
                id: \.0) { land in
                Ellipse()
                    .fill(land.4 == 0
                          ? Color(red: 0.24, green: 0.46,
                                  blue: 0.26)
                              .opacity(0.75)
                          : Color(red: 0.52, green: 0.44,
                                  blue: 0.26)
                              .opacity(0.70))
                    .frame(width: diameter * land.2,
                           height: diameter * land.3)
                    .offset(x: diameter * land.0,
                            y: diameter * land.1)
                    .blur(radius: diameter * 0.015)
            }
            // 雲の帯（緯度方向に流れる白い筋）と渦
            ForEach(
                [(-0.10, -0.32, 0.62, 0.10, -8.0),
                 (0.08, -0.06, 0.72, 0.09, 5.0),
                 (-0.06, 0.22, 0.58, 0.10, -4.0),
                 (0.16, 0.38, 0.44, 0.08, 7.0)]
                    as [(CGFloat, CGFloat, CGFloat,
                         CGFloat, Double)],
                id: \.1) { cloud in
                Ellipse()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: diameter * cloud.2,
                           height: diameter * cloud.3)
                    .rotationEffect(
                        .degrees(cloud.4))
                    .offset(x: diameter * cloud.0,
                            y: diameter * cloud.1)
                    .blur(radius: diameter * 0.025)
            }
            // 渦巻く低気圧の雲
            Circle()
                .stroke(Color.white.opacity(0.65),
                        lineWidth: diameter * 0.035)
                .frame(width: diameter * 0.20,
                       height: diameter * 0.20)
                .offset(x: diameter * 0.24,
                        y: diameter * -0.30)
                .blur(radius: diameter * 0.02)
            // 極冠
            Ellipse()
                .fill(Color.white.opacity(0.85))
                .frame(width: diameter * 0.36,
                       height: diameter * 0.13)
                .offset(y: -diameter * 0.45)
                .blur(radius: diameter * 0.02)
            // 薄い大気のリム（内側に青くにじむ）
            Circle()
                .stroke(Color(red: 0.45, green: 0.68,
                              blue: 1.0).opacity(0.55),
                        lineWidth: diameter * 0.045)
                .blur(radius: diameter * 0.02)
        }
    }

    /// 火星: 赤茶色の地表、暗い玄武岩領域、
    /// 明るい砂塵、小さな極冠。大気はほぼ無し
    private var marsSurface: some View {
        ZStack {
            // 暗い領域（大シルチスのような三角の暗部）
            Ellipse()
                .fill(Color(red: 0.30, green: 0.18,
                            blue: 0.12).opacity(0.55))
                .frame(width: diameter * 0.52,
                       height: diameter * 0.40)
                .rotationEffect(.degrees(-18))
                .offset(x: diameter * 0.14,
                        y: diameter * 0.02)
                .blur(radius: diameter * 0.04)
            // 赤道帯の暗い筋
            Ellipse()
                .fill(Color.black.opacity(0.18))
                .frame(width: diameter * 0.95,
                       height: diameter * 0.22)
                .offset(y: diameter * 0.24)
                .blur(radius: diameter * 0.05)
            // 明るい砂塵の平原
            Ellipse()
                .fill(Color(red: 0.96, green: 0.72,
                            blue: 0.50).opacity(0.35))
                .frame(width: diameter * 0.56,
                       height: diameter * 0.34)
                .offset(x: -diameter * 0.20,
                        y: -diameter * 0.18)
                .blur(radius: diameter * 0.05)
            // マリネリス峡谷らしい暗い切れ込み
            Capsule()
                .fill(Color.black.opacity(0.28))
                .frame(width: diameter * 0.46,
                       height: diameter * 0.045)
                .rotationEffect(.degrees(-9))
                .offset(x: -diameter * 0.08,
                        y: diameter * 0.10)
                .blur(radius: diameter * 0.012)
            // 極冠（地球より小さく）
            Ellipse()
                .fill(Color.white.opacity(0.80))
                .frame(width: diameter * 0.22,
                       height: diameter * 0.09)
                .offset(y: -diameter * 0.46)
                .blur(radius: diameter * 0.015)
        }
    }

    /// 木星: クリーム〜茶の緯度縞（波打つ境界）、
    /// 大赤斑、極域のくすみ
    private var jupiterSurface: some View {
        ZStack {
            // 緯度帯。明帯（クリーム）と暗帯（茶）を
            // 交互に、太さと濃さを変えて重ねる
            ForEach(
                [(-0.38, 0.13, 0.30), (-0.27, 0.09, 0.12),
                 (-0.18, 0.11, 0.42), (-0.07, 0.10, 0.10),
                 (0.03, 0.12, 0.36), (0.15, 0.09, 0.14),
                 (0.25, 0.11, 0.40), (0.37, 0.12, 0.26)]
                    as [(CGFloat, CGFloat, Double)],
                id: \.0) { band in
                Ellipse()
                    .fill(Color(red: 0.58, green: 0.42,
                                blue: 0.26)
                        .opacity(band.2))
                    .frame(width: diameter * 1.08,
                           height: diameter * band.1)
                    .offset(y: diameter * band.0)
                    .blur(radius: diameter * 0.018)
            }
            // 帯の境界の波打ち（小さい渦の連なり）
            ForEach(
                [(-0.30, -0.12), (-0.10, -0.13),
                 (0.12, -0.11), (0.30, -0.12),
                 (-0.22, 0.09), (0.02, 0.10),
                 (0.24, 0.09)]
                    as [(CGFloat, CGFloat)],
                id: \.0) { eddy in
                Ellipse()
                    .fill(Color.white.opacity(0.30))
                    .frame(width: diameter * 0.16,
                           height: diameter * 0.07)
                    .offset(x: diameter * eddy.0,
                            y: diameter * eddy.1)
                    .blur(radius: diameter * 0.02)
            }
            // 大赤斑（外側の淡い縁＋濃い中心）
            Ellipse()
                .fill(Color(red: 0.85, green: 0.55,
                            blue: 0.38).opacity(0.55))
                .frame(width: diameter * 0.38,
                       height: diameter * 0.22)
                .offset(x: diameter * 0.16,
                        y: diameter * 0.19)
                .blur(radius: diameter * 0.015)
            Ellipse()
                .fill(Color(red: 0.72, green: 0.32,
                            blue: 0.20).opacity(0.75))
                .frame(width: diameter * 0.30,
                       height: diameter * 0.16)
                .offset(x: diameter * 0.16,
                        y: diameter * 0.19)
                .blur(radius: diameter * 0.012)
            // 極域のくすみ
            Ellipse()
                .fill(Color(red: 0.45, green: 0.42,
                        blue: 0.38).opacity(0.35))
                .frame(width: diameter * 0.70,
                       height: diameter * 0.24)
                .offset(y: -diameter * 0.44)
                .blur(radius: diameter * 0.04)
            Ellipse()
                .fill(Color(red: 0.45, green: 0.42,
                        blue: 0.38).opacity(0.30))
                .frame(width: diameter * 0.66,
                       height: diameter * 0.22)
                .offset(y: diameter * 0.45)
                .blur(radius: diameter * 0.04)
        }
    }

    /// 土星: 淡い金色の縞（木星よりずっと控えめ）、
    /// 北極のくすみ。環は呼び出し側で描く
    private var saturnSurface: some View {
        ZStack {
            ForEach(
                [(-0.30, 0.11, 0.14), (-0.16, 0.09, 0.08),
                 (-0.03, 0.12, 0.16), (0.11, 0.09, 0.09),
                 (0.24, 0.11, 0.13), (0.37, 0.10, 0.10)]
                    as [(CGFloat, CGFloat, Double)],
                id: \.0) { band in
                Ellipse()
                    .fill(Color(red: 0.62, green: 0.52,
                                blue: 0.34)
                        .opacity(band.2))
                    .frame(width: diameter * 1.08,
                           height: diameter * band.1)
                    .offset(y: diameter * band.0)
                    .blur(radius: diameter * 0.025)
            }
            // 赤道の明るい帯
            Ellipse()
                .fill(Color.white.opacity(0.20))
                .frame(width: diameter * 1.05,
                       height: diameter * 0.14)
                .offset(y: diameter * 0.04)
                .blur(radius: diameter * 0.03)
            // 北極のくすみ（六角形は小さいため省略）
            Ellipse()
                .fill(Color(red: 0.50, green: 0.52,
                        blue: 0.48).opacity(0.32))
                .frame(width: diameter * 0.52,
                       height: diameter * 0.20)
                .offset(y: -diameter * 0.45)
                .blur(radius: diameter * 0.035)
        }
    }
}

/// ワープ遷移のオーバーレイ。中心から放射状に伸びる
/// 星条＋光のフラッシュ＋広がるリング。
/// progress 0→1の前半で加速し、後半で減速して消える
struct GalaxyWarpOverlay: View {
    var progress: Double

    var body: some View {
        let p = min(max(progress, 0), 1)
        // 山なりの強さ（中間で最大）
        let intensity = sin(p * Double.pi)
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2,
                                 y: geo.size.height / 2)
            let maxRadius = hypot(geo.size.width,
                                  geo.size.height) / 2
            ZStack {
                Canvas { context, size in
                    let c = CGPoint(x: size.width / 2,
                                    y: size.height / 2)
                    // 星条。角度は黄金角で散らし、長さと
                    // 明るさは決定的な疑似乱数でばらつかせる
                    for index in 0..<110 {
                        let seed = Double(index)
                        let angle = seed * 2.39996
                        let jitter = abs(sin(seed * 12.9898)
                                         * 43758.5453)
                            .truncatingRemainder(
                                dividingBy: 1)
                        let speed = 0.55 + jitter * 0.9
                        let head = (0.04 + p * speed)
                            * maxRadius
                        let length = (0.10 + jitter * 0.30)
                            * maxRadius * intensity
                        let tail = max(head - length, 0)
                        let dx = cos(angle)
                        let dy = sin(angle)
                        var path = Path()
                        path.move(to: CGPoint(
                            x: c.x + dx * tail,
                            y: c.y + dy * tail))
                        path.addLine(to: CGPoint(
                            x: c.x + dx * head,
                            y: c.y + dy * head))
                        // 星条は白〜青白のみ（実写寄り）
                        let tint: Color = index % 3 == 0
                            ? Color(red: 0.78, green: 0.86,
                                    blue: 1.0)
                            : .white
                        context.stroke(
                            path,
                            with: .color(tint.opacity(
                                (0.25 + jitter * 0.75)
                                    * intensity)),
                            lineWidth: 1 + jitter * 1.8)
                    }
                }
                // 中心のフラッシュ
                Circle()
                    .fill(RadialGradient(
                        colors: [
                            Color.white.opacity(
                                0.95 * intensity),
                            Color(red: 0.65, green: 0.74,
                                  blue: 1.0)
                                .opacity(0.38 * intensity),
                            .clear,
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: maxRadius * 0.85))
                    .frame(width: maxRadius * 2,
                           height: maxRadius * 2)
                    .position(center)
                // 広がるリング
                Circle()
                    .stroke(Color.white.opacity(
                        0.55 * intensity), lineWidth: 2)
                    .frame(width: 60 + CGFloat(p)
                           * maxRadius * 1.7,
                           height: 60 + CGFloat(p)
                           * maxRadius * 1.7)
                    .position(center)
                    .blur(radius: 1.5)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
