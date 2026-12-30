import SwiftUI
import AVFoundation

@main
struct YTLiteApp: App {
    init() {
        // 画像等のHTTPキャッシュ。デコード済み画像はImageCache側で
        // 持つため、こちらは二重保持を避けて控えめにする
        // （メモリ16MB／ディスク128MB）。
        URLCache.shared = URLCache(memoryCapacity: 16 * 1024 * 1024,
                                   diskCapacity: 128 * 1024 * 1024)
        // Cookie自動処理をしない共有セッションを用意する
        AppNetwork.prepare()
        // バックグラウンド再生用。Info.plist の UIBackgroundModes=audio と対。
        // 有効化（setActive）は再生開始時まで遅らせる。起動時に有効化すると
        // 他アプリで再生中の音楽を止めてしまうため。
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .moviePlayback,
            options: Settings.mixWithOthers ? [.mixWithOthers] : [])
    }

    @AppStorage(Settings.themeModeKey) private var themeMode = "dark"
    @AppStorage(Settings.liquidGlassKey) private var liquidGlass = true
    @AppStorage(Settings.liquidGlassTransparencyKey)
    private var liquidGlassTransparency = "standard"
    @AppStorage(Settings.appLanguageKey) private var appLanguage = "ja"
    @Environment(\.scenePhase) private var scenePhase

    /// 公式風タブバー（自前浮遊カプセル）の占有高さ。
    /// safeAreaInsetはTabView内へ伝わらないため、各スクロール
    /// 画面の末尾余白用にEnvironmentで配る。旧iOSでは自前
    /// バーにならないため0
    private var customTabBarBottomInset: CGFloat {
        #if compiler(>=6.2)
        if liquidGlass, #available(iOS 26.0, *) {
            return 54
        }
        #endif
        return 0
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.ytLiquidGlass, liquidGlass)
                .environment(\.ytCustomTabBarBottomInset,
                             customTabBarBottomInset)
                .environment(\.ytLiquidGlassTransparency,
                             liquidGlassTransparency)
                // 表示言語に合わせて日付・数値書式も切り替える。
                // UI文字列自体はL10n辞書で切り替わる
                .environment(\.locale,
                             Locale(identifier: appLanguage == "en"
                                    ? "en_US" : "ja_JP"))
                .task {
                    // Siriのパラメータ付きフレーズ
                    // （「YTLiteで◯◯を再生」）用に、
                    // プレイリスト名の候補をシステムへ渡す
                    SiriShortcutUpdater.refresh()
                    // 初回再生のマニフェスト取得を速くするため事前接続
                    StreamProxyLoader.preconnect()
                }
                .preferredColorScheme(themeMode == "light" ? .light
                                      : themeMode == "system" ? nil : .dark)
                .onChange(of: scenePhase) { _, phase in
                    // 接続は放置すると切れるため、前面復帰のたびに
                    // 事前接続し直して初回タップの解決・マニフェスト
                    // 取得からDNS+TLSを外す
                    if phase == .active {
                        StreamProxyLoader.preconnect()
                    }
                }
        }
    }
}
