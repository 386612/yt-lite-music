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
            return Color(red: 0.62, green: 0.45, blue: 1.0)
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
                                     blue: 1.0).opacity(0.65),
                        radius: 14)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("銀河マップ"))
    }

    /// 周回軌道の破線楕円（2本、傾けて重ねる）
    private func orbitRings(size: CGSize) -> some View {
        ZStack {
            Ellipse()
                .stroke(Color(red: 0.63, green: 0.73,
                              blue: 1.0).opacity(0.34),
                        style: StrokeStyle(
                            lineWidth: 1,
                            dash: [5, 6]))
                .frame(width: size.width * 0.74,
                       height: size.height * 0.34)
                .rotationEffect(.degrees(-14))
            Ellipse()
                .stroke(Color(red: 1.0, green: 0.67,
                              blue: 0.82).opacity(0.26),
                        style: StrokeStyle(
                            lineWidth: 1,
                            dash: [5, 6]))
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
                    SpacePlanetGlow(
                        color: glowColor, opacity: 0.42,
                        diameter: diameter * 2.1)
                    // 土星風の輪（惑星の後ろ半分だけ
                    // 見えるよう、惑星より先に描く）
                    Ellipse()
                        .stroke(LinearGradient(
                            colors: [
                                glowColor.opacity(0.05),
                                glowColor.opacity(0.55),
                                Color.white.opacity(0.35),
                                glowColor.opacity(0.05),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing),
                                lineWidth: 3)
                        .frame(width: diameter * 1.52,
                               height: diameter * 0.42)
                        .rotationEffect(.degrees(-16))
                        .blur(radius: 0.6)
                    planetArtwork(diameter: diameter)
                    SpacePlanetShade(glowColor: glowColor)
                        .frame(width: diameter,
                               height: diameter)
                }
                .frame(width: diameter * 1.56,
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
                light: Color(red: 1.0, green: 0.85,
                             blue: 0.64),
                dark: Color(red: 0.48, green: 0.16,
                            blue: 0.61),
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
                orbitPlanet(
                    label: L("ホーム"), phase: 0.0, time: t,
                    light: Color(red: 1.0, green: 0.89,
                                 blue: 0.70),
                    dark: Color(red: 0.88, green: 0.35,
                                blue: 0.23),
                    diameter: 58 * scale, ring: false,
                    action: { onSelectSystem(0) })
                    .position(x: size.width * 0.16,
                              y: size.height * 0.33)
                orbitPlanet(
                    label: L("探す"), phase: 1.7, time: t,
                    light: Color(red: 0.70, green: 0.90,
                                 blue: 1.0),
                    dark: Color(red: 0.23, green: 0.42,
                                blue: 0.88),
                    diameter: 52 * scale, ring: false,
                    action: { onSelectSystem(1) })
                    .position(x: size.width * 0.85,
                              y: size.height * 0.29)
                orbitPlanet(
                    label: L("ライブラリ"), phase: 3.4,
                    time: t,
                    light: Color(red: 0.89, green: 0.70,
                                 blue: 1.0),
                    dark: Color(red: 0.48, green: 0.16,
                                blue: 0.62),
                    diameter: 62 * scale, ring: true,
                    action: { onSelectSystem(2) })
                    .position(x: size.width * 0.82,
                              y: size.height * 0.75)
                orbitPlanet(
                    label: L("設定"), phase: 5.1, time: t,
                    light: Color(red: 0.81, green: 0.85,
                                 blue: 1.0),
                    dark: Color(red: 0.29, green: 0.35,
                                blue: 0.66),
                    diameter: 42 * scale, ring: false,
                    action: onOpenSettings)
                    .position(x: size.width * 0.15,
                              y: size.height * 0.77)
            }
        }
    }

    private func orbitPlanet(
        label: String, phase: Double, time: TimeInterval,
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
                        color: dark, opacity: 0.46,
                        diameter: diameter * 2.0)
                    if ring {
                        Ellipse()
                            .stroke(LinearGradient(
                                colors: [
                                    dark.opacity(0.05),
                                    light.opacity(0.65),
                                    dark.opacity(0.05),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing),
                                    lineWidth: 2.4)
                            .frame(width: diameter * 1.58,
                                   height: diameter * 0.42)
                            .rotationEffect(.degrees(-16))
                    }
                    // 惑星本体は静止画なので一度だけ
                    // ラスタライズし、浮遊はレイヤーの
                    // 移動だけで済ませる（斑点のblurを
                    // 毎フレーム再計算しない）
                    ZStack {
                        GalaxyProceduralPlanet(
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
                        .opacity(0.9), radius: 10)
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

/// 手続き生成の惑星（グラデーション＋クレーター風の
/// 斑点）。周回惑星と、曲が無い時の中心惑星に使う
struct GalaxyProceduralPlanet: View {
    var light: Color
    var dark: Color
    var diameter: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    stops: [
                        .init(color: light, location: 0),
                        .init(color: dark, location: 0.72),
                        .init(color: dark.opacity(0.85),
                              location: 1),
                    ],
                    center: UnitPoint(x: 0.32, y: 0.28),
                    startRadius: 0,
                    endRadius: diameter * 0.85))
            // 斑点（クレーター／雲の帯の代わり）
            Ellipse()
                .fill(Color.white.opacity(0.16))
                .frame(width: diameter * 0.52,
                       height: diameter * 0.16)
                .offset(x: -diameter * 0.10,
                        y: -diameter * 0.16)
                .blur(radius: diameter * 0.05)
            Ellipse()
                .fill(Color.black.opacity(0.18))
                .frame(width: diameter * 0.62,
                       height: diameter * 0.18)
                .offset(x: diameter * 0.08,
                        y: diameter * 0.14)
                .blur(radius: diameter * 0.06)
            Circle()
                .fill(Color.white.opacity(0.20))
                .frame(width: diameter * 0.20,
                       height: diameter * 0.20)
                .offset(x: diameter * 0.18,
                        y: -diameter * 0.24)
                .blur(radius: diameter * 0.04)
            Circle()
                .fill(Color.black.opacity(0.16))
                .frame(width: diameter * 0.26,
                       height: diameter * 0.26)
                .offset(x: -diameter * 0.22,
                        y: diameter * 0.24)
                .blur(radius: diameter * 0.05)
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay {
            Circle().stroke(Color.white.opacity(0.20),
                            lineWidth: 0.8)
        }
        .allowsHitTesting(false)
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
                        let tint: Color = index % 5 == 0
                            ? Color(red: 1.0, green: 0.72,
                                    blue: 0.86)
                            : index % 3 == 0
                            ? Color(red: 0.68, green: 0.80,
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
                            Color(red: 0.55, green: 0.65,
                                  blue: 1.0)
                                .opacity(0.45 * intensity),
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
