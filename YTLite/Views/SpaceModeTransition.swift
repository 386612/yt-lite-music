import SwiftUI

/// スペースモード切替の要求受け口。設定シート内の
/// トグルは即座に保存値を変えず、ここへ要求を出す。
/// RootViewが切替専用演出を再生し、フラッシュの瞬間に
/// 実際の保存値（Settings.spaceMode）を切り替える。
/// 演出中の再要求は無視する（連打対策）
@MainActor
final class SpaceModeSwitchCenter: ObservableObject {
    static let shared = SpaceModeSwitchCenter()
    @Published private(set) var pendingTarget: Bool?

    private init() {}

    func request(_ target: Bool) {
        guard pendingTarget == nil else { return }
        pendingTarget = target
    }

    func finish() {
        pendingTarget = nil
    }
}

/// スペースモード切替専用のフルスクリーン演出。
/// 進行度はTimelineViewの時刻から求めるため、
/// Canvasの星条まで滑らかに動く。実UIの切替は
/// RootViewがswitchPointの時刻に合わせる
struct SpaceModeTransitionOverlay: View {
    /// 切替先（true=スペースモードへ）
    let target: Bool
    let startDate: Date
    let duration: Double
    let reduceMotion: Bool

    /// 実UIを切り替える進行度（フラッシュの瞬間）
    static func switchPoint(target: Bool) -> Double {
        target ? 0.72 : 0.55
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) {
            context in
            let p = min(max(
                context.date.timeIntervalSince(startDate)
                    / duration, 0), 1)
            content(progress: p)
        }
        .ignoresSafeArea()
        // 演出中は下のUIへタップを通さない
        .contentShape(Rectangle())
        .accessibilityHidden(true)
    }

    /// a→b区間を0→1へ滑らかに写す
    private func ramp(_ p: Double,
                      _ a: Double, _ b: Double) -> Double {
        let t = min(max((p - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    @ViewBuilder
    private func content(progress p: Double) -> some View {
        let switchPoint = Self.switchPoint(target: target)
        // 暗転の膜。切替前後で山なりに濃くなり、
        // 最後は新しいUIを透かして消える
        let veil = target
            ? ramp(p, 0, 0.18)
                * (1 - ramp(p, switchPoint, 1))
            : ramp(p, 0, 0.32)
                * (1 - ramp(p, switchPoint, 1))
        // フラッシュは切替瞬間に鋭く光る
        let flash = exp(-pow((p - switchPoint) / 0.055, 2))
        ZStack {
            Color.black.opacity(veil * 0.94)

            if !reduceMotion {
                // 星雲の開花（ON）／収束（OFF）
                nebulaBloom(progress: p)
                // 星条＋フラッシュ＋リングは銀河マップの
                // ワープ部品を流用。OFFは進行度を逆に渡し、
                // 星が中心へ吸い込まれる向きにする
                GalaxyWarpOverlay(progress: target
                    ? ramp(p, 0.10, 0.78)
                    : 1 - ramp(p, 0.02, 0.72))
                planet(progress: p)
            }

            title(progress: p)

            // 切替瞬間の白い閃光
            RadialGradient(
                colors: [
                    Color.white.opacity(0.95 * flash),
                    Color(red: 0.70, green: 0.80, blue: 1.0)
                        .opacity(0.45 * flash),
                    .clear,
                ],
                center: .center,
                startRadius: 0, endRadius: 520)
                .blendMode(.screen)
        }
    }

    /// 星雲が中心から開花するように広がる3色の発光。
    /// OFFでは逆に中心へ潰れていく
    private func nebulaBloom(progress p: Double) -> some View {
        let bloom = target
            ? ramp(p, 0.22, 0.80)
            : 1 - ramp(p, 0.05, 0.60)
        let fade = target
            ? bloom * (1 - ramp(p, 0.80, 1))
            : bloom
        // 実在の星雲色（水素の赤・酸素の青緑・
        // 反射星雲の青）で、発光も控えめに
        let colors: [(Color, CGFloat, CGFloat)] = [
            (Color(red: 0.72, green: 0.25, blue: 0.20),
             -90, -120),
            (Color(red: 0.15, green: 0.50, blue: 0.52),
             110, -40),
            (Color(red: 0.20, green: 0.38, blue: 0.80),
             0, 130),
        ]
        return ZStack {
            ForEach(Array(colors.enumerated()),
                    id: \.offset) { _, item in
                Circle()
                    .fill(RadialGradient(
                        colors: [
                            item.0.opacity(0.34 * fade),
                            item.0.opacity(0.11 * fade),
                            .clear,
                        ],
                        center: .center,
                        startRadius: 0, endRadius: 300))
                    .frame(width: 600, height: 600)
                    .offset(x: item.1 * CGFloat(bloom),
                            y: item.2 * CGFloat(bloom))
                    .scaleEffect(0.35 + 1.15 * bloom)
            }
        }
        .blendMode(.screen)
    }

    /// 惑星。ONでは下から昇って中心で弾け、
    /// OFFでは中心の光の点へ潰れる
    private func planet(progress p: Double) -> some View {
        let rise = target
            ? ramp(p, 0.42, 0.80)
            : 1 - ramp(p, 0.05, 0.55)
        let burst = target ? ramp(p, 0.72, 0.92) : 0
        return ZStack {
            // 地球型惑星（青い海・白い雲・夜側は暗く）
            Circle()
                .fill(RadialGradient(
                    colors: [
                        Color(red: 0.78, green: 0.87, blue: 0.95),
                        Color(red: 0.28, green: 0.52, blue: 0.80),
                        Color(red: 0.10, green: 0.26, blue: 0.55),
                        Color(red: 0.03, green: 0.06, blue: 0.18),
                    ],
                    center: UnitPoint(x: 0.32, y: 0.30),
                    startRadius: 4, endRadius: 105))
                .frame(width: 168, height: 168)
                .overlay {
                    // 雲の帯
                    ZStack {
                        Ellipse()
                            .fill(Color.white.opacity(0.35))
                            .frame(width: 120, height: 26)
                            .offset(x: -14, y: -34)
                            .blur(radius: 7)
                        Ellipse()
                            .fill(Color.white.opacity(0.28))
                            .frame(width: 140, height: 30)
                            .offset(x: 10, y: 18)
                            .blur(radius: 8)
                    }
                    .frame(width: 168, height: 168)
                    .clipShape(Circle())
                }
                .shadow(color: Color(red: 0.35, green: 0.55,
                                     blue: 0.95)
                            .opacity(0.45),
                        radius: 36)
            // 薄い環（氷の粒の円盤らしく細く2本）
            Ellipse()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color(red: 0.88, green: 0.86,
                                  blue: 0.80).opacity(0.55),
                            Color.clear,
                        ],
                        startPoint: .leading,
                        endPoint: .trailing),
                    lineWidth: 2.4)
                .frame(width: 256, height: 66)
                .rotationEffect(.degrees(-14))
            Ellipse()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color.white.opacity(0.30),
                            Color.clear,
                        ],
                        startPoint: .leading,
                        endPoint: .trailing),
                    lineWidth: 1.2)
                .frame(width: 236, height: 60)
                .rotationEffect(.degrees(-14))
        }
        .scaleEffect((0.55 + 0.45 * rise)
                     * (1 + 0.35 * burst))
        .offset(y: target
                ? 300 * (1 - rise) + 120
                : 120 * rise)
        .opacity(min(rise * 1.6, 1) * (1 - burst))
    }

    /// 「SPACE MODE」の文字。ONでは1文字ずつ光って
    /// 現れ字間が広がり、OFFでは収束しながら消える
    private func title(progress p: Double) -> some View {
        let letters = Array("SPACE MODE")
        let spacing = target
            ? 2 + 11 * ramp(p, 0.36, 0.78)
            : 13 - 11 * ramp(p, 0.05, 0.50)
        let wholeFade = target
            ? 1 - ramp(p, 0.84, 1)
            : 1 - ramp(p, 0.30, 0.58)
        return VStack(spacing: 14) {
            HStack(spacing: spacing) {
                ForEach(Array(letters.enumerated()),
                        id: \.offset) { index, letter in
                    let appear = target
                        ? ramp(p, 0.36 + Double(index) * 0.024,
                               0.54 + Double(index) * 0.024)
                        : 1 - ramp(p,
                                   0.05 + Double(index) * 0.018,
                                   0.34 + Double(index) * 0.018)
                    Text(String(letter))
                        .font(.system(size: 34, weight: .heavy,
                                      design: .rounded))
                        .foregroundColor(.white)
                        .shadow(color: Color(red: 0.55,
                                             green: 0.70,
                                             blue: 1.0)
                                    .opacity(0.95 * appear),
                                radius: 16)
                        .opacity(appear)
                        .scaleEffect(0.65 + 0.35 * appear)
                        .offset(y: (1 - appear)
                                * (target ? 20 : -14))
                        .blur(radius: (1 - appear) * 5)
                }
            }
            Text(verbatim: target
                 ? L("銀河マップへ")
                 : L("スペースモード"))
                .font(.system(size: 13, weight: .semibold))
                .tracking(4)
                .foregroundColor(
                    Color(red: 0.75, green: 0.82, blue: 1.0))
                .opacity((target
                          ? ramp(p, 0.58, 0.76)
                          : 1 - ramp(p, 0.05, 0.35))
                         * wholeFade)
        }
        .opacity(wholeFade)
        .offset(y: -150)
    }
}

/// スペースモード用トグル。トラックは星雲グラデーション、
/// つまみはリング付き惑星。ONで惑星が右へ滑って光る
struct SpaceModeToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.42,
                                  dampingFraction: 0.72)) {
                configuration.isOn.toggle()
            }
        } label: {
            ZStack(alignment: configuration.isOn
                   ? .trailing : .leading) {
                Capsule()
                    .fill(configuration.isOn
                          ? LinearGradient(
                              colors: [
                                  Color(red: 0.08, green: 0.16,
                                        blue: 0.42),
                                  Color(red: 0.10, green: 0.42,
                                        blue: 0.52),
                              ],
                              startPoint: .leading,
                              endPoint: .trailing)
                          : LinearGradient(
                              colors: [Color.gray.opacity(0.35),
                                       Color.gray.opacity(0.35)],
                              startPoint: .leading,
                              endPoint: .trailing))
                    .frame(width: 56, height: 32)
                    .overlay {
                        // トラック内の星
                        if configuration.isOn {
                            ForEach(0..<7, id: \.self) { index in
                                Circle()
                                    .fill(Color.white
                                        .opacity(0.55
                                                 + 0.45
                                                 * abs(sin(
                                                    Double(index)
                                                    * 2.4))))
                                    .frame(width: 2.2, height: 2.2)
                                    .offset(
                                        x: -20 + CGFloat(index) * 6.5,
                                        y: index % 2 == 0
                                            ? -7 : 7)
                            }
                        }
                    }
                    .shadow(color: configuration.isOn
                            ? Color(red: 0.35, green: 0.55,
                                    blue: 0.95).opacity(0.45)
                            : .clear,
                            radius: 9)
                // つまみ＝惑星
                ZStack {
                    Circle()
                        .fill(RadialGradient(
                            colors: configuration.isOn
                                ? [
                                    Color(red: 0.82, green: 0.90,
                                          blue: 0.96),
                                    Color(red: 0.30, green: 0.54,
                                          blue: 0.82),
                                    Color(red: 0.08, green: 0.20,
                                          blue: 0.48),
                                ]
                                : [
                                    Color.white,
                                    Color(red: 0.82, green: 0.84,
                                          blue: 0.90),
                                    Color(red: 0.55, green: 0.58,
                                          blue: 0.68),
                                ],
                            center: UnitPoint(x: 0.32, y: 0.30),
                            startRadius: 1, endRadius: 17))
                        .frame(width: 27, height: 27)
                    Ellipse()
                        .stroke(Color.white.opacity(
                            configuration.isOn ? 0.55 : 0.30),
                                lineWidth: 1.1)
                        .frame(width: 38, height: 11)
                        .rotationEffect(.degrees(-16))
                }
                .padding(.horizontal, 3)
                .rotationEffect(.degrees(
                    configuration.isOn ? 360 : 0))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) {
                Text(verbatim: L("スペースモード"))
            }
        }
    }
}
