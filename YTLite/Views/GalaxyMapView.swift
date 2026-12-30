import SwiftUI
import UIKit

/// スペースモードの惑星描画部品（太陽系シミュレーション
/// と切替演出で共用）。惑星本体の手続き描画・土星の環・
/// ワープ星条オーバーレイを持つ

/// 土星の環。氷粒の円盤をC環・B環・A環の
/// 3帯で描き、B環とA環の間にカッシーニの
/// 間隙（暗い隙間）を空ける。帯の半径比は
/// 実物（土星半径比: C環1.24〜1.53、
/// B環1.53〜1.95、間隙1.95〜2.03、
/// A環2.03〜2.27）に合わせる。円を縦に
/// 潰して描くことで、帯の太さも環面の
/// 傾き（約16度）に合わせて圧縮される
struct SaturnRingView: View {
    var diameter: CGFloat

    var body: some View {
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
                    drawWarpStreaks(context: &context,
                                    size: size,
                                    progress: p,
                                    intensity: intensity,
                                    maxRadius: maxRadius)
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

    /// 星条。角度は黄金角で散らし、長さと明るさは
    /// 決定的な疑似乱数でばらつかせる。色は白〜青白のみ
    private func drawWarpStreaks(
        context: inout GraphicsContext, size: CGSize,
        progress: Double, intensity: Double,
        maxRadius: CGFloat) {
        let center = CGPoint(x: size.width / 2,
                             y: size.height / 2)
        for index in 0..<110 {
            let seed: Double = Double(index)
            let angle: Double = seed * 2.39996
            let hashed: Double = abs(
                sin(seed * 12.9898) * 43758.5453)
            let jitter: Double = hashed
                .truncatingRemainder(dividingBy: 1)
            let speed: Double = 0.55 + jitter * 0.9
            let head: CGFloat = CGFloat(0.04 + progress * speed)
                * maxRadius
            let length: CGFloat = CGFloat(
                (0.10 + jitter * 0.30) * intensity) * maxRadius
            let tail: CGFloat = max(head - length, 0)
            let dx: CGFloat = cos(angle)
            let dy: CGFloat = sin(angle)
            var path = Path()
            path.move(to: CGPoint(x: center.x + dx * tail,
                                  y: center.y + dy * tail))
            path.addLine(to: CGPoint(x: center.x + dx * head,
                                     y: center.y + dy * head))
            let tint: Color = index % 3 == 0
                ? Color(red: 0.78, green: 0.86, blue: 1.0)
                : .white
            let opacity: Double = (0.25 + jitter * 0.75)
                * intensity
            let width: CGFloat = CGFloat(1 + jitter * 1.8)
            context.stroke(path,
                           with: .color(tint.opacity(opacity)),
                           lineWidth: width)
        }
    }
}
