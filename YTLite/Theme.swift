import SwiftUI
import UIKit

/// 公式アプリの配色（ライト/ダーク両対応、システム追従）
enum YTColor {
    /// QLEDテーマ（有機EL向けの純黒基調で、黒い画素を
    /// 消灯して消費電力を抑える配色）かどうか。色の取得の
    /// たびにUserDefaultsを読まないようキャッシュし、
    /// UserDefaults変更通知で無効化する（テーマ変更は
    /// @AppStorage経由で書き込まれるため通知で拾える）
    private static let qledLock = NSLock()
    private static var cachedIsQLED: Bool?
    private static var defaultsObserver: NSObjectProtocol?

    private static var isQLED: Bool {
        qledLock.lock()
        if let cachedIsQLED {
            qledLock.unlock()
            return cachedIsQLED
        }
        let value = UserDefaults.standard.string(
            forKey: Settings.themeModeKey) == "qled"
        cachedIsQLED = value
        if defaultsObserver == nil {
            defaultsObserver = NotificationCenter.default
                .addObserver(
                    forName: UserDefaults.didChangeNotification,
                    object: nil, queue: nil) { _ in
                    YTColor.qledLock.lock()
                    YTColor.cachedIsQLED = nil
                    YTColor.qledLock.unlock()
                }
        }
        qledLock.unlock()
        return value
    }

    /// 配色一式。dynamic Colorの生成は初回だけにし、
    /// 以降は同じColorを返す（取得ごとの生成を避ける）
    private struct Palette {
        var background: Color
        var surface: Color
        var surfaceDim: Color
        var primaryText: Color
        var secondaryText: Color
        var divider: Color
        var creatorPill: Color
        var placeholder: Color
    }

    private static func dynamic(light: UIColor,
                                dark: UIColor) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static let standardPalette = Palette(
        // 背景 ダーク #0f0f0f / ライト #ffffff
        background: dynamic(
            light: .white,
            dark: UIColor(red: 0.059, green: 0.059,
                          blue: 0.059, alpha: 1)),
        // チップ・ピル・検索欄などの面
        surface: dynamic(
            light: UIColor(red: 0.95, green: 0.95,
                           blue: 0.95, alpha: 1),
            dark: UIColor(red: 0.153, green: 0.153,
                          blue: 0.153, alpha: 1)),
        // 説明欄などの面
        surfaceDim: dynamic(
            light: UIColor(red: 0.96, green: 0.96,
                           blue: 0.96, alpha: 1),
            dark: UIColor(red: 0.122, green: 0.122,
                          blue: 0.122, alpha: 1)),
        primaryText: dynamic(
            light: UIColor(red: 0.06, green: 0.06,
                           blue: 0.06, alpha: 1),
            dark: .white),
        // 補助テキスト
        secondaryText: dynamic(
            light: UIColor(red: 0.38, green: 0.38,
                           blue: 0.38, alpha: 1),
            dark: UIColor(red: 0.667, green: 0.667,
                          blue: 0.667, alpha: 1)),
        divider: dynamic(
            light: UIColor(white: 0.88, alpha: 1),
            dark: UIColor(white: 0.2, alpha: 1)),
        // 投稿主コメントの名前ピル背景（公式風）
        creatorPill: dynamic(
            light: UIColor(white: 0.90, alpha: 1),
            dark: UIColor(white: 0.24, alpha: 1)),
        placeholder: dynamic(
            light: UIColor(white: 0.9, alpha: 1),
            dark: UIColor(white: 0.18, alpha: 1)))

    /// QLEDは純黒基調（ライト／ダークによらず固定）
    private static let qledPalette = Palette(
        background: Color(.black),
        surface: Color(UIColor(white: 0.08, alpha: 1)),
        surfaceDim: Color(UIColor(white: 0.06, alpha: 1)),
        primaryText: Color(.white),
        secondaryText: Color(
            UIColor(red: 0.667, green: 0.667,
                    blue: 0.667, alpha: 1)),
        divider: Color(UIColor(white: 0.14, alpha: 1)),
        creatorPill: Color(UIColor(white: 0.14, alpha: 1)),
        placeholder: Color(UIColor(white: 0.10, alpha: 1)))

    private static var palette: Palette {
        isQLED ? qledPalette : standardPalette
    }

    static var background: Color { palette.background }
    static var surface: Color { palette.surface }
    static var surfaceDim: Color { palette.surfaceDim }
    static var primaryText: Color { palette.primaryText }
    static var secondaryText: Color { palette.secondaryText }
    static var divider: Color { palette.divider }
    static var creatorPill: Color { palette.creatorPill }
    static var placeholder: Color { palette.placeholder }
    static let red = Color(red: 1.0, green: 0.0, blue: 0.2)
    /// 公式のリンク・トグルON色（#3ea6ff）
    static let blue = Color(red: 0.243, green: 0.651, blue: 1.0)
}

/// 実験設定（公式風タブバー24項目＋マイページ
/// グラデーション14項目）の初期値の定義。
/// MiscViews内の@AppStorage初期値・設定画面の「初期値」表示・
/// 変更項目コピーの比較・初期値リセットは全てここを参照する
/// （以前は各所に同じ数値が重複し、片方だけ変えると
/// 表示とリセットがずれる形だった）。RootViewの公式風
/// タブバー用@AppStorage初期値もここを参照する。
/// 保存キーはModels.swiftのSettings.*Keyのまま変えていない
enum YTExperimentDefaults {
    // 公式風タブバー（ダーク）
    static let officialTabDarkTint = 0.75
    static let officialTabDarkGlossTop = 0.00
    static let officialTabDarkGlossMiddle = 0.00
    static let officialTabDarkGlossBottom = 0.00
    static let officialTabDarkRimTop = 0.05
    static let officialTabDarkRimMiddle = 0.05
    static let officialTabDarkRimBottom = 0.05
    static let officialTabDarkPill = 0.12
    static let officialTabDarkPillRim = 0.12
    static let officialTabDarkShadow = 0.00
    // 公式風タブバー（ライト）
    static let officialTabLightTint = 0.30
    static let officialTabLightGlossTop = 0.30
    static let officialTabLightGlossMiddle = 0.10
    static let officialTabLightGlossBottom = 0.03
    static let officialTabLightRimTop = 0.55
    static let officialTabLightRimMiddle = 0.20
    static let officialTabLightRimBottom = 0.30
    static let officialTabLightPill = 0.10
    static let officialTabLightPillRim = 0.35
    static let officialTabLightShadow = 0.12
    // 公式風タブバー（共通）
    static let officialTabSaturation = 1.35
    static let officialTabRimWidth = 0.8
    static let officialTabPillRimWidth = 0.7
    static let officialTabInactiveIconOpacity = 0.92
    // マイページグラデーション（ダーク／ライト／共通）
    static let myPageGradientDarkCenter = 0.55
    static let myPageGradientDarkMiddle = 0.18
    static let myPageGradientDarkOuter = 0.05
    static let myPageGradientLightCenter = 0.32
    static let myPageGradientLightMiddle = 0.10
    static let myPageGradientLightOuter = 0.03
    static let myPageGradientMiddleLocation = 0.45
    static let myPageGradientOuterLocation = 0.65
    static let myPageGradientRadius = 450.0
    static let myPageGradientHeight = 600.0
    static let myPageGradientTopOverflow = 100.0
    static let myPageGradientCenterX = 45.0
    static let myPageGradientCenterY = 49.0
    static let myPageGradientSaturation = 2.0
}

/// Liquid Glass（iOS 26）対応。軽量のため適用先は小さいボタン・
/// ピル・タブバーとホーム上部バーだけに絞る。映像全体や広い
/// パネルに掛けると動く映像の屈折計算が常時走って重くなるため
/// 使わない。
/// 常時アニメーションも付けない（interactiveの押下反応のみ）。
/// Xcode 26 SDK未満でビルドされた場合はコンパイル時に外れ、
/// 従来の半透明黒で表示される（旧iOSでも同じフォールバック）。
/// 設定「デザイン」で既存デザインに切り替えると、iOS 26でも
/// 全て従来の半透明黒＋従来型タブバーに戻る。切り替えを即時
/// 反映するため、設定値はYTLiteAppの@AppStorageからEnvironmentで
/// 全体へ配る（ViewModifier内の@AppStorage監視だけでは、設定画面
/// 側で変えても既存ビューのモディファイアが再評価されず、
/// ガラスのまま戻らないことがあった）。
private struct YTLiquidGlassKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var ytLiquidGlass: Bool {
        get { self[YTLiquidGlassKey.self] }
        set { self[YTLiquidGlassKey.self] = newValue }
    }
}

/// Liquid Glassの透明感設定（Settings.liquidGlassTransparencyKey
/// の値）。デザイン設定と同じくYTLiteAppの@AppStorageから
/// Environmentで配り、設定画面で変えたら即時反映させる
private struct YTLiquidGlassTransparencyKey: EnvironmentKey {
    static let defaultValue = "standard"
}

extension EnvironmentValues {
    var ytLiquidGlassTransparency: String {
        get { self[YTLiquidGlassTransparencyKey.self] }
        set { self[YTLiquidGlassTransparencyKey.self] = newValue }
    }
}



#if compiler(>=6.2)
/// 透明感設定からガラス素材を作る。未知の値は従来の
/// regular＋黒0.3 tintに戻す
@available(iOS 26.0, *)
private func ytGlass(transparency: String,
                     dark: Bool = true,
                     interactive: Bool = false,
                     officialTabBar: Bool = false,
                     officialTabBarTintOpacity: Double =
                         YTExperimentDefaults.officialTabDarkTint)
    -> Glass {
    // 公式風タブバーだけは提示画像に寄せてclearガラス＋
    // tintにし、後ろのサムネイルの色と粒を透かしつつ
    // 明るい背景でも白アイコンが埋もれないようしっかり
    // トーンダウンする（乗算ブレンドの重ねはバーが
    // 真っ白になったため使わない）。tint濃さは設定→
    // その他→実験で変えられる（初期値ダーク黒0.70／
    // ライト白0.30）
    if officialTabBar {
        let glass = Glass.clear.tint(
            dark ? Color.black.opacity(
                       officialTabBarTintOpacity)
                 : Color.white.opacity(
                       officialTabBarTintOpacity))
        return interactive ? glass.interactive() : glass
    }
    let glass: Glass
    switch transparency {
    case "black015":
        glass = .regular.tint(.black.opacity(0.15))
    case "black01":
        glass = .regular.tint(.black.opacity(0.1))
    case "none":
        glass = .regular
    case "clear":
        glass = .clear
    default:
        glass = .regular.tint(.black.opacity(0.3))
    }
    return interactive ? glass.interactive() : glass
}
#endif

/// ホーム／Music上部バー用のすりガラス背景。既存デザインの
/// タブバー（RootViewのclassicTabBar、通常表示時）と
/// 同じ素材・同じ被せ濃さにする。clearガラス＋薄い
/// 被せでは透明すぎてすりガラスに見えなかったため戻した。
/// デザインによらず同じ質感。被せ色は全画面共通で背景色
/// （Musicだけ黒被せだと他より暗く見えたため揃えた）
struct YTFrostedBackground: View {
    var overlay: Color = YTColor.background
    var overlayOpacity: Double = 0.65
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            overlay.opacity(overlayOpacity)
        }
        .animation(.easeInOut(duration: 0.6), value: overlayOpacity)
    }
}


extension View {




    /// ピル（カプセル）用ガラス。既存デザイン・旧iOSでは半透明黒
    /// カプセルになる（左下の時間表示など、明るい映像上でも
    /// 読めるよう背景が要る箇所用）。interactiveは押下・
    /// スライド時にガラスが反応する公式風タブバー用
    func ytGlassCapsule(fallback: Color = Color.black.opacity(0.65),
                        interactive: Bool = false,
                        officialTabBar: Bool = false,
                        officialTabBarTintOpacity: Double =
                            YTExperimentDefaults.officialTabDarkTint)
        -> some View {
        modifier(YTGlassCapsuleModifier(
            fallback: fallback, interactive: interactive,
            officialTabBar: officialTabBar,
            officialTabBarTintOpacity:
                officialTabBarTintOpacity))
    }

    /// 角丸矩形用ガラス（通知ピル・スクラブ表示など小さい面だけ）
    func ytGlassRounded(_ radius: CGFloat,
                        fallback: Color = Color.black.opacity(0.65))
        -> some View {
        modifier(YTGlassRoundedModifier(radius: radius,
                                        fallback: fallback))
    }

    /// シート背景。iOS 26ではシステムがシート自体をガラス化する
    /// ため、既存デザインでは不透明背景を敷いて戻す。
    /// Liquid Glass時はシステム任せ（従来通り）。
    func ytSheetBackground() -> some View {
        modifier(YTSheetBackgroundModifier())
    }

}



private struct YTGlassCircleOnlyModifier: ViewModifier {
    var size: CGFloat
    var fallback: Color?
    var frosted: Bool = false
    var enabled: Bool = true
    @Environment(\.ytLiquidGlass) private var liquidGlass
    @Environment(\.ytLiquidGlassTransparency)
    private var transparency
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if enabled, liquidGlass, frosted {
            content.background {
                Circle().fill(.ultraThinMaterial)
                    .frame(width: size, height: size)
            }
        } else if enabled, liquidGlass, #available(iOS 26.0, *) {
            content.background {
                Color.clear
                    .frame(width: size, height: size)
                    .glassEffect(
                        ytGlass(transparency: transparency,
                                dark: colorScheme == .dark,
                                interactive: true),
                        in: Circle())
            }
        } else if enabled, let fallback {
            content.background {
                Circle()
                    .fill(fallback)
                    .frame(width: size, height: size)
            }
        } else {
            content
        }
        #else
        if enabled, let fallback {
            content.background {
                Circle()
                    .fill(fallback)
                    .frame(width: size, height: size)
            }
        } else {
            content
        }
        #endif
    }
}

private struct YTSheetBackgroundModifier: ViewModifier {
    @Environment(\.ytLiquidGlass) private var liquidGlass

    @ViewBuilder
    func body(content: Content) -> some View {
        if liquidGlass {
            content
        } else {
            content.presentationBackground(YTColor.background)
        }
    }
}

private struct YTGlassCircleModifier: ViewModifier {
    var interactive: Bool
    var fallback: Color
    var frosted: Bool = false
    @Environment(\.ytLiquidGlass) private var liquidGlass
    @Environment(\.ytLiquidGlassTransparency)
    private var transparency
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if liquidGlass, frosted {
            content.background(.ultraThinMaterial)
                .clipShape(Circle())
        } else if liquidGlass, #available(iOS 26.0, *) {
            content.glassEffect(
                ytGlass(transparency: transparency,
                        dark: colorScheme == .dark,
                        interactive: interactive),
                in: Circle())
        } else {
            content.background(fallback).clipShape(Circle())
        }
        #else
        content.background(fallback).clipShape(Circle())
        #endif
    }
}

private struct YTGlassCapsuleModifier: ViewModifier {
    var fallback: Color
    var frosted: Bool = false
    var interactive: Bool = false
    var officialTabBar: Bool = false
    var officialTabBarTintOpacity: Double =
        YTExperimentDefaults.officialTabDarkTint
    @Environment(\.ytLiquidGlass) private var liquidGlass
    @Environment(\.ytLiquidGlassTransparency)
    private var transparency
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if liquidGlass, frosted {
            content.background(.ultraThinMaterial)
                .clipShape(Capsule())
        } else if liquidGlass, #available(iOS 26.0, *) {
            content.glassEffect(
                ytGlass(transparency: transparency,
                        dark: colorScheme == .dark,
                        interactive: interactive,
                        officialTabBar: officialTabBar,
                        officialTabBarTintOpacity:
                            officialTabBarTintOpacity),
                in: Capsule())
        } else {
            content.background(fallback).clipShape(Capsule())
        }
        #else
        content.background(fallback).clipShape(Capsule())
        #endif
    }
}

private struct YTGlassRoundedModifier: ViewModifier {
    var radius: CGFloat
    var fallback: Color
    var frosted: Bool = false
    @Environment(\.ytLiquidGlass) private var liquidGlass
    @Environment(\.ytLiquidGlassTransparency)
    private var transparency
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if liquidGlass, frosted {
            content.background(.ultraThinMaterial)
                .cornerRadius(radius)
        } else if liquidGlass, #available(iOS 26.0, *) {
            content.glassEffect(
                ytGlass(transparency: transparency,
                        dark: colorScheme == .dark),
                in: RoundedRectangle(cornerRadius: radius))
        } else {
            content.background(fallback).cornerRadius(radius)
        }
        #else
        content.background(fallback).cornerRadius(radius)
        #endif
    }
}

/// タブバーの見た目。Liquid Glass時はiOS 26で不透明背景を敷かず、
/// システムのLiquid Glassタブバー（浮遊カプセル）に任せる
/// （公式現行方式。自前描画より軽い）。旧iOSでは従来通り不透明に
/// して、映像が透けて茶色っぽくなるのを防ぐ。
/// iOS 26で既存デザインの時は、toolbarBackgroundを不透明にしても
/// 浮遊カプセルの形自体はシステム側で決まって戻らないため、
/// システムタブバーを隠してRootViewの自前従来型タブバーに替える。
struct YTTabBarStyle: ViewModifier {
    var liquidGlass: Bool

    func body(content: Content) -> some View {
        // 分岐で修飾子の有無を変えるとタブ内コンテンツの型が
        // 変わり、デザイン切替で画面が作り直されてUITabへの
        // 結び付け直し（共有クラッシュ）の元になるため、
        // 修飾子は常時付け、値だけを切り替える
        content
            .toolbarBackground(YTColor.background, for: .tabBar)
            .toolbarBackground(isLiquidGlass ? .hidden : .visible,
                               for: .tabBar)
    }

    private var isLiquidGlass: Bool {
        #if compiler(>=6.2)
        if liquidGlass, #available(iOS 26.0, *) { return true }
        #endif
        return false
    }
}

extension ToolbarContent {
    /// iOS 26はツールバー項目に共有ガラス背景が自動で付く。
    /// 既存デザインではそれを隠して従来の素のボタンに戻す。
    @ToolbarContentBuilder
    func ytToolbarGlass(_ liquidGlass: Bool) -> some ToolbarContent {
        #if compiler(>=6.2)
        if !liquidGlass, #available(iOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// 既存デザイン（iOS 26）でシステムタブバーを隠す。各タブの
/// ルートビューに付ける必要がある（TabView自体への指定は効かない）。
struct YTHideSystemTabBar: ViewModifier {
    var hidden: Bool

    func body(content: Content) -> some View {
        // YTTabBarStyleと同じ理由で、修飾子の有無ではなく
        // 値だけを切り替える（タブ内コンテンツの型を保つ）
        content.toolbar(hidden ? .hidden : .visible, for: .tabBar)
    }
}


struct AvatarView: View {
    let url: URL?
    var size: CGFloat = 36
    var initial: String? = nil

    private var maxPixelSize: Int { size > 64 ? 256 : 128 }

    var body: some View {
        // 画像がキャッシュ済みなら頭文字自体を描かない。
        // 以前は画像の下に敷いたままだったため、選択時の
        // 再描画・押下時の半透明化・挿入トランジションの
        // どれかで画像の不透明度が一瞬下がると、頭文字が
        // 透けて一瞬見えていた（plainボタン＋フェード無効化
        // だけでは直らなかった）。描かなければ透けようがない
        let hasCachedImage = url.map {
            ImageCache.shared.cached(
                $0, maxPixelSize: maxPixelSize,
                allowSmaller: true,
                cropsBlackBars: false) != nil
        } ?? false
        ZStack {
            Circle().fill(Color(white: 0.25))
            if !hasCachedImage, let initial, !initial.isEmpty {
                Text(String(initial.prefix(1)))
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundColor(.white)
            }
            CachedImage(url: url, maxPixelSize: maxPixelSize,
                        fadesIn: false, cropsBlackBars: false)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}





/// 押下時にラベルを半透明にしないボタンスタイル。
/// 既定／plainでも環境によって押下時に不透明度が下がり、
/// アバター画像の下のプレースホルダが透けて見えるため、
/// アバター行ではこれを使う
struct YTNoDimButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

