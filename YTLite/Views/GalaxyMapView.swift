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
                    // 非現実的なため。輪はガス惑星の
                    // ライブラリ惑星だけに残す）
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
                kind: .gasGiant,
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
                // ホーム＝砂漠惑星（火星寄り）
                orbitPlanet(
                    label: L("ホーム"), phase: 0.0, time: t,
                    kind: .desert,
                    light: Color(red: 0.92, green: 0.72,
                                 blue: 0.52),
                    dark: Color(red: 0.55, green: 0.28,
                                blue: 0.16),
                    diameter: 58 * scale, ring: false,
                    action: { onSelectSystem(0) })
                    .position(x: size.width * 0.16,
                              y: size.height * 0.33)
                // 探す＝氷惑星（海王星寄りの淡い青）
                orbitPlanet(
                    label: L("探す"), phase: 1.7, time: t,
                    kind: .ice,
                    light: Color(red: 0.82, green: 0.92,
                                 blue: 0.97),
                    dark: Color(red: 0.25, green: 0.45,
                                blue: 0.68),
                    diameter: 52 * scale, ring: false,
                    action: { onSelectSystem(1) })
                    .position(x: size.width * 0.85,
                              y: size.height * 0.29)
                // ライブラリ＝環のあるガス惑星（土星寄り）
                orbitPlanet(
                    label: L("ライブラリ"), phase: 3.4,
                    time: t,
                    kind: .gasGiant,
                    light: Color(red: 0.93, green: 0.82,
                                 blue: 0.64),
                    dark: Color(red: 0.52, green: 0.36,
                                blue: 0.22),
                    diameter: 62 * scale, ring: true,
                    action: { onSelectSystem(2) })
                    .position(x: size.width * 0.82,
                              y: size.height * 0.75)
                // 設定＝岩石惑星（月寄りの灰色）
                orbitPlanet(
                    label: L("設定"), phase: 5.1, time: t,
                    kind: .rocky,
                    light: Color(red: 0.85, green: 0.86,
                                 blue: 0.88),
                    dark: Color(red: 0.32, green: 0.33,
                                blue: 0.36),
                    diameter: 42 * scale, ring: false,
                    action: onOpenSettings)
                    .position(x: size.width * 0.15,
                              y: size.height * 0.77)
            }
        }
    }

    private func orbitPlanet(
        label: String, phase: Double, time: TimeInterval,
        kind: GalaxyPlanetKind,
        light: Color, dark: Color, diameter: CGFloat,
        ring: Bool, action: @escaping () -> Void
    ) -> some View {
        let floatY = reduceMotion
            ? 0 : sin(time * 0.85 + phase) * 7
        let floatX = reduceMotion
            ? 0 : cos(time * 0.62 + phase) * 3.5
        return Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    SpacePlanetGlow(
                        color: dark, opacity: 0.18,
                        diameter: diameter * 1.9)
                    if ring {
                        // 実在の環は氷の粒の薄い円盤。
                        // 細い線を3本重ね、カッシーニの
                        // 間隙らしい濃淡を付ける
                        ZStack {
                            ForEach(
                                [(1.62, 0.34, 1.6),
                                 (1.50, 0.55, 2.2),
                                 (1.36, 0.28, 1.4)]
                                    as [(CGFloat, Double,
                                         CGFloat)],
                                id: \.0) { ringSpec in
                                Ellipse()
                                    .stroke(LinearGradient(
                                        colors: [
                                            Color.clear,
                                            Color(red: 0.88,
                                                  green: 0.84,
                                                  blue: 0.74)
                                                .opacity(
                                                    ringSpec.1),
                                            Color.clear,
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing),
                                            lineWidth:
                                                ringSpec.2)
                                    .frame(
                                        width: diameter
                                            * ringSpec.0,
                                        height: diameter
                                            * ringSpec.0
                                            * 0.27)
                            }
                        }
                        .rotationEffect(.degrees(-16))
                    }
                    // 惑星本体は静止画なので一度だけ
                    // ラスタライズし、浮遊はレイヤーの
                    // 移動だけで済ませる（斑点のblurを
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
                }
                .frame(width: diameter * 1.62,
                       height: diameter * 1.16)
                Text(verbatim: label)
                    .font(.system(size: 12,
                                  weight: .semibold))
                    .foregroundColor(.white.opacity(0.94))
                    .shadow(color: Color(
                        red: 0.59, green: 0.71, blue: 1.0)
                        .opacity(0.45), radius: 8)
                    .shadow(color: .black.opacity(0.8),
                            radius: 5)
            }
            // タップ判定は惑星より広めに取る
            .frame(width: max(diameter * 1.75, 84),
                   height: diameter * 1.16 + 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: floatX, y: floatY)
        .accessibilityLabel(label)
    }
}

/// 周回惑星の種類。実在の惑星タイプに寄せ、
/// 表面の模様の作り方を分ける
enum GalaxyPlanetKind {
    /// ガス惑星（縞模様＋大赤斑風の渦）
    case gasGiant
    /// 岩石惑星（クレーター）
    case rocky
    /// 氷惑星（淡い縞と明るい縁）
    case ice
    /// 砂漠惑星（地形の濃淡と極冠）
    case desert
}

/// 手続き生成の惑星。球面の明暗はSpacePlanetShadeが
/// 上から付けるため、ここでは表面の模様だけを描く。
/// 斑点の漫画感を避け、種類ごとの実在感のある
/// 模様（縞・クレーター・地形）を低コントラストで入れる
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
        case .gasGiant:
            // 緯度方向の縞（帯ごとに濃淡と太さを変える）
            ZStack {
                ForEach(
                    [(-0.34, 0.10, 0.16), (-0.20, 0.07, 0.10),
                     (-0.08, 0.12, 0.20), (0.05, 0.06, 0.08),
                     (0.16, 0.11, 0.18), (0.30, 0.08, 0.12)]
                        as [(CGFloat, CGFloat, Double)],
                    id: \.0) { band in
                    Ellipse()
                        .fill(Color.black.opacity(band.2))
                        .frame(width: diameter * 1.05,
                               height: diameter * band.1)
                        .offset(y: diameter * band.0)
                        .blur(radius: diameter * 0.03)
                }
                // 大赤斑風の渦
                Ellipse()
                    .fill(Color(red: 0.72, green: 0.36,
                                blue: 0.24).opacity(0.55))
                    .frame(width: diameter * 0.30,
                           height: diameter * 0.17)
                    .offset(x: diameter * 0.14,
                            y: diameter * 0.13)
                    .blur(radius: diameter * 0.02)
            }
        case .rocky:
            // クレーター（影の円＋光の縁をずらして重ねる）
            ZStack {
                ForEach(
                    [(-0.20, -0.14, 0.20), (0.16, -0.26, 0.13),
                     (0.24, 0.10, 0.17), (-0.08, 0.22, 0.12),
                     (-0.30, 0.16, 0.09), (0.02, -0.02, 0.08)]
                        as [(CGFloat, CGFloat, CGFloat)],
                    id: \.0) { crater in
                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(0.20))
                            .frame(
                                width: diameter * crater.2,
                                height: diameter * crater.2)
                            .offset(
                                x: diameter * crater.2 * 0.10,
                                y: diameter * crater.2 * 0.10)
                        Circle()
                            .stroke(Color.white.opacity(0.28),
                                    lineWidth: 1)
                            .frame(
                                width: diameter * crater.2,
                                height: diameter * crater.2)
                    }
                    .offset(x: diameter * crater.0,
                            y: diameter * crater.1)
                }
                // 海（暗い平原）
                Ellipse()
                    .fill(Color.black.opacity(0.16))
                    .frame(width: diameter * 0.55,
                           height: diameter * 0.42)
                    .offset(x: -diameter * 0.16,
                            y: -diameter * 0.10)
                    .blur(radius: diameter * 0.06)
            }
        case .ice:
            // 淡い縞と、極の明るさ。模様は最小限に
            ZStack {
                ForEach(
                    [(-0.22, 0.09, 0.10), (0.02, 0.07, 0.07),
                     (0.24, 0.10, 0.12)]
                        as [(CGFloat, CGFloat, Double)],
                    id: \.0) { band in
                    Ellipse()
                        .fill(Color.white.opacity(band.2))
                        .frame(width: diameter * 1.05,
                               height: diameter * band.1)
                        .offset(y: diameter * band.0)
                        .blur(radius: diameter * 0.04)
                }
                Ellipse()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: diameter * 0.42,
                           height: diameter * 0.16)
                    .offset(y: -diameter * 0.40)
                    .blur(radius: diameter * 0.04)
            }
        case .desert:
            // 地形の濃淡（暗い高地・明るい砂塵）と極冠
            ZStack {
                Ellipse()
                    .fill(Color.black.opacity(0.20))
                    .frame(width: diameter * 0.72,
                           height: diameter * 0.34)
                    .offset(x: diameter * 0.06,
                            y: diameter * 0.16)
                    .blur(radius: diameter * 0.07)
                Ellipse()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: diameter * 0.50,
                           height: diameter * 0.26)
                    .offset(x: -diameter * 0.18,
                            y: -diameter * 0.14)
                    .blur(radius: diameter * 0.06)
                Ellipse()
                    .fill(Color.white.opacity(0.75))
                    .frame(width: diameter * 0.30,
                           height: diameter * 0.12)
                    .offset(y: -diameter * 0.44)
                    .blur(radius: diameter * 0.02)
            }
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
