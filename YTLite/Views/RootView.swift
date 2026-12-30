import SwiftUI
import UIKit

/// Music専用版のルート。ホーム／探す／ライブラリの
/// 3タブと、再生バー／再生画面のオーバーレイを持つ。
struct RootView: View {
    @StateObject private var session = PlaybackSession()
    /// ショートカット（App Intents）からの操作の受け口
    @ObservedObject private var shortcutCenter =
        MusicShortcutCenter.shared
    /// MusicViewの表示信号。専用版では常時trueで、
    /// 初期取得の開始条件としてMusicView側が読む
    @State private var musicPresented = true
    /// Musicのナビゲーション状態だけを購読する（タブ選択・
    /// 詳細表示をタブバーへ反映するため）。検索入力や再生画面
    /// プルでRoot全体が再評価されないよう、MusicState全体は
    /// 購読しない入れ物として保持する
    @StateObject private var musicNav: MusicNavigationState
    /// Musicの共有状態（タブ中身と再生バー等で共有）
    @State private var musicState: MusicState

    init() {
        let nav = MusicNavigationState()
        _musicNav = StateObject(wrappedValue: nav)
        _musicState = State(initialValue: MusicState(nav: nav))
    }
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Settings.liquidGlassKey) private var liquidGlass = true
    /// スペースモード。ONでタブを廃止し、実物比の
    /// 太陽系シミュレーションを航行するUIに差し替える
    @AppStorage(Settings.spaceModeKey)
    private var spaceMode = false
    /// 惑星に追従して浮遊パネルを表示中の星系
    /// （0=ホーム 1=探す 2=ライブラリ、nilは自由航行）
    @State private var focusedSystem: Int?
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    /// スペースモード切替の要求受け口（設定シートの
    /// トグルから来る。演出のフラッシュ瞬間に実切替）
    @ObservedObject private var spaceSwitchCenter =
        SpaceModeSwitchCenter.shared
    /// 切替演出の状態。targetがnilの間は演出なし
    /// （起動時に既にONでも演出は出ない）
    @State private var spaceTransitionTarget: Bool?
    @State private var spaceTransitionStart = Date()
    @State private var spaceTransitionDuration: Double = 1.4

    /// 通信量HUD（設定→診断）。最前面に重ねる
    @AppStorage(Settings.trafficHUDEnabledKey)
    private var trafficHUDEnabled = false
    @AppStorage(Settings.requestTickerEnabledKey)
    private var requestTickerEnabled = false
    /// 公式風タブバーのタップ確定の重複防止。タップは
    /// Button、スライド確定はDragGestureで受けるため、
    /// 小さく滑らせて離すと両方が同じタブで発火し得る
    @State private var lastCustomTabTapIndex = -1
    @State private var lastCustomTabTapAt = Date.distantPast
    @State private var playerRateWarning: String?

    /// 公式風タブバーが実際に使えるか（Liquid Glass設定で
    /// iOS 26のみ。タブバー以外は通常のLiquid Glass）
    private var useOfficialTabBar: Bool {
        #if compiler(>=6.2)
        if liquidGlass, #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    /// iOS 26で既存デザイン／公式風の時、システムの浮遊
    /// カプセル型タブバーを隠して自前タブバーに替える。
    /// 既存はtoolbarBackgroundを不透明にしても形が戻らず、
    /// 公式風はシステム側のtintを濃くできないため。
    private var useCustomTabBar: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return !liquidGlass || useOfficialTabBar
        }
        #endif
        return false
    }

    /// 自前タブバーを敷くか（既存／公式風）
    private var showCustomBar: Bool {
        useCustomTabBar
    }

    /// 通常Liquid Glassのシステムタブバーが実際に表示されるか
    /// （iOS 26で通常Liquid Glass設定の時だけ）。この時だけ
    /// タブバーのラベル文字を消してアイコンのみにする。
    /// 公式風・既存の自前タブバーと旧iOSのシステムタブバーは
    /// 対象外（公式風は自前側でラベル無し、既存はラベル付き）
    private var isLiquidGlassTabBar: Bool {
        #if compiler(>=6.2)
        if liquidGlass, !useOfficialTabBar,
           #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    /// TabViewの選択（0=ホーム 1=探す 2=ライブラリ）
    private var tabSelection: Binding<Int> {
        Binding(
            get: { musicNav.tab },
            set: { newValue in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                // タブを押したら開いている詳細は閉じる。
                // 詳細が無く探すタブの再タップなら、検索結果を
                // 消して最初の検索画面（履歴表示）へ戻す
                if musicNav.openedList != nil {
                    musicNav.openedList = nil
                    musicNav.openedTracks = []
                } else if newValue == 1, musicNav.tab == 1 {
                    musicState.search.resetSearch()
                }
                withTransaction(transaction) {
                    musicNav.tab = newValue
                }
            }
        )
    }

    /// 自前タブバーの項目
    private var customTabBarItems: [(icon: String, label: String)] {
        [("house.fill", L("ホーム")),
         ("safari.fill", L("探す")),
         ("music.note.list", L("ライブラリ"))]
    }

    /// 自前タブバーのタップ処理。従来型・公式風で共通にし、
    /// 詳細閉じ／検索リセット／ライブラリ再取得を揃える
    private func customTabBarTap(_ index: Int) {
        let now = Date()
        if index == lastCustomTabTapIndex,
           now.timeIntervalSince(lastCustomTabTapAt) < 0.25 {
            return
        }
        lastCustomTabTapIndex = index
        lastCustomTabTapAt = now
        // 詳細は閉じ、ライブラリは取り直す
        // （同じタブの再タップでも）。詳細が無く
        // 探すタブの再タップなら、検索結果を消して
        // 最初の検索画面（履歴表示）へ戻す
        if musicNav.openedList != nil {
            musicNav.openedList = nil
            musicNav.openedTracks = []
        } else if index == 1,
                  musicNav.tab == 1 {
            musicState.search.resetSearch()
        }
        if index == 2 {
            musicNav.libraryLoadRequest += 1
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            musicNav.tab = index
        }
    }

    /// 公式風Liquid Glassの自前タブバー。本体は
    /// OfficialTabBarViewへ切り出す。ドラッグ状態・実験設定を
    /// RootViewの@State/@AppStorageに置くと、指追従のたびに
    /// Root全体（タブ中身含む）が再評価されるため、
    /// 購読範囲をバー自体に閉じる
    private var officialTabBar: some View {
        OfficialTabBarView(
            items: customTabBarItems,
            displaySelected: musicNav.tab,
            onTap: { customTabBarTap($0) })
    }

    /// 既存デザイン用の従来型タブバー（全幅）。
    /// 常にすりガラスで、後ろのコンテンツがぼけて透ける。
    /// Musicは常時黒地だが、後ろのコンテンツは透かす。
    /// 上枠の区切り線は付けない
    private var classicTabBar: some View {
        let items = customTabBarItems
        let selected = musicNav.tab
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    Button {
                        customTabBarTap(index)
                    } label: {
                        VStack(spacing: 1) {
                            Image(systemName: item.icon)
                                .font(.system(size: 19))
                                .frame(height: 24)
                            Text(item.label)
                                .font(.system(size: 10))
                                .lineLimit(1)
                        }
                        // 黒地のすりガラス上では、テーマによらず
                        // 白系で読めるようにする。選択時の
                        // 色変化はフェードさせる
                        .foregroundColor(selected == index
                                         ? Color.white
                                         : Color.white.opacity(0.6))
                        .animation(.easeInOut(duration: 0.2),
                                   value: selected)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                        .padding(.bottom, 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.label)
                    .accessibilityAddTraits(
                        selected == index
                            ? .isSelected : [])
                }
            }
        }
        .background {
            ZStack {
                // 黒を敷くと後ろのコンテンツが透けず、
                // すりガラスに見えなくなるため敷かない
                // （黒の被せだけ濃くする）
                Rectangle().fill(.ultraThinMaterial)
                Color.black.opacity(spaceMode ? 0.32 : 0.65)
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    /// ショートカットのコールド起動で再生開始まで
    /// タブ中身の生成を後回しにしているか。実行系
    /// （Music chrome）だけ先に入れ、タブ中身は
    /// 再生が始まってから作る
    private var tabContentDeferred: Bool {
        shortcutCenter.deferTabContent
    }

    @ViewBuilder
    private func musicTabContent(_ index: Int) -> some View {
        if tabContentDeferred {
            // 再生開始までタブ中身を作らない（実行系は
            // chrome側が担う）。背景だけ敷いておく
            Color.black
                .modifier(MusicPlayerTabBarHideModifier(
                    nowPlaying: musicState.nowPlaying,
                    baseHidden: showCustomBar))
        } else {
            MusicView(isPresented: $musicPresented,
                      player: session.player,
                      state: musicState, part: .tab(index))
                // 再生画面の展開中はタブバーも隠す（再生画面の
                // 背景の上にタブバーだけ残らないように）
                .modifier(MusicPlayerTabBarHideModifier(
                    nowPlaying: musicState.nowPlaying,
                    baseHidden: showCustomBar))
        }
    }

    /// システムタブバーのボタン。Liquid Glass時はラベル文字を
    /// 消してアイコンのみにし（読み上げ名は残す）、
    /// それ以外は従来通りアイコン＋ラベル
    @ViewBuilder
    private func tabLabel(_ title: String,
                          icon: String) -> some View {
        if isLiquidGlassTabBar {
            // アイコンを小さくして浮遊カプセルの高さを詰める。
            // カプセル自体の高さはシステム側で決まるため、
            // 実際に細くなるかは実機次第
            Image(systemName: icon)
                .font(.system(size: 17))
                .accessibilityLabel(title)
        } else {
            Label(title, systemImage: icon)
        }
    }

    /// タブ構成。ホーム／探す／ライブラリの3タブ。
    /// TabViewは作り直さない（デザイン切替はタブバーの
    /// 表示・背景の値だけを変える）
    private var modernTabView: some View {
        TabView(selection: tabSelection) {
            Tab(value: 0) {
                musicTabContent(0)
            } label: {
                tabLabel(L("ホーム"), icon: "house.fill")
            }
            Tab(value: 1) {
                musicTabContent(1)
            } label: {
                tabLabel(L("探す"), icon: "safari.fill")
            }
            Tab(value: 2) {
                musicTabContent(2)
            } label: {
                tabLabel(L("ライブラリ"),
                         icon: "music.note.list")
            }
        }
    }

    // MARK: - 太陽系シミュレーション（スペースモード）

    /// 自由航行中かを共有状態へ反映する
    /// （背景描画の可否と浮遊ミニ惑星の出し分け用。
    /// パネル表示中はパネル側の背景だけが描く）
    private func syncGalaxyMapVisible() {
        musicNav.galaxyMapVisible =
            spaceMode && focusedSystem == nil
    }

    /// タブの代わり。太陽系シミュレーションの上に、
    /// 星系（旧タブ中身3つ）を浮遊パネルとして重ねる。
    /// 中身は全て階層に残し表示だけ切り替えることで
    /// スクロール位置・検索状態・詳細表示を保つ。
    /// 惑星への飛行・追従・離脱はSolarSystemViewが担い、
    /// 到着でfocusedSystemが入りパネルが現れる
    private var solarContainer: some View {
        GeometryReader { geo in
            ZStack {
                SolarSystemView(
                    session: session, state: musicState,
                    focusedSystem: $focusedSystem,
                    onOpenSettings: { openSettings() },
                    onOpenNowPlaying: {
                        session.requestMusicNowPlaying()
                    })
                ForEach(0..<3, id: \.self) { index in
                    systemPanel(index, size: geo.size)
                        .opacity(focusedSystem == index
                                 ? 1 : 0)
                        .offset(y: focusedSystem == index
                                ? 0 : 36)
                        .scaleEffect(focusedSystem == index
                                     ? 1 : 0.97)
                        .allowsHitTesting(
                            focusedSystem == index)
                        .accessibilityHidden(
                            focusedSystem != index)
                        .animation(
                            .spring(response: 0.55,
                                    dampingFraction: 0.88),
                            value: focusedSystem)
                }
            }
        }
    }

    /// 星系中身の浮遊パネル。惑星が画面上部に見える
    /// よう上を空け、ガラスの縁で空間に浮かせる。
    /// 中身のスクロール等の既存操作はそのまま使える
    private func systemPanel(_ index: Int,
                             size: CGSize) -> some View {
        VStack(spacing: 0) {
            Spacer()
                .frame(height: size.height * 0.17)
            musicTabContent(index)
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .overlay {
                    RoundedRectangle(cornerRadius: 28)
                        .stroke(Color(red: 0.63, green: 0.73,
                                      blue: 1.0)
                            .opacity(0.38), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.55),
                        radius: 24, y: 10)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
        }
        // 再生画面の展開中はパネルも消す
        .modifier(MusicPlayerExpansionFadeModifier(
            nowPlaying: musicState.nowPlaying,
            enabled: true))
    }

    /// 設定惑星（土星）から既存の設定シートを開く
    private func openSettings() {
        musicState.chrome.settingsLoginScope =
            Auth.loginScope
        musicState.chrome.showSettings = true
    }

    /// スペースモード切替演出を再生する。実切替
    /// （保存値の書き換え）はフラッシュの瞬間に行い、
    /// 演出中の再要求は受け口側で無視される。
    /// Reduce Motion時は短いフェードだけにする
    private func startSpaceModeTransition(to target: Bool) {
        guard spaceTransitionTarget == nil,
              target != spaceMode else {
            spaceSwitchCenter.finish()
            return
        }
        // 検索キーボードを出したまま切り替えない
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil, from: nil, for: nil)
        let duration = reduceMotion
            ? 0.45 : (target ? 1.4 : 0.9)
        spaceTransitionDuration = duration
        spaceTransitionStart = Date()
        spaceTransitionTarget = target
        let switchDelay = duration
            * SpaceModeTransitionOverlay
                .switchPoint(target: target)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds:
                UInt64(switchDelay * 1_000_000_000))
            // フラッシュの瞬間に実UIを切り替える。
            // spaceModeのonChangeで太陽系の初期化と
            // 背景描画の同期が走る
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                spaceMode = target
            }
            try? await Task.sleep(nanoseconds:
                UInt64((duration - switchDelay + 0.05)
                       * 1_000_000_000))
            spaceTransitionTarget = nil
            spaceSwitchCenter.finish()
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // Musicの背景は各タブと再生画面側が持つ。
            // TabViewの背面に1枚置く形は、TabView自体の
            // 不透明描画に隠れて真っ暗なままになった
            Group {
                if spaceMode {
                    solarContainer
                } else {
                    modernTabView
                    .modifier(YTTabBarStyle(
                        liquidGlass: liquidGlass
                            && !useOfficialTabBar))
                    // Liquid Glass時はタブバーのラベル文字を
                    // 消す。tabLabel側でアイコンのみにしても、
                    // UIKit側に一度作られたタブ項目の
                    // タイトルはデザイン切替で更新されず
                    // 残ることがある（実機で消えなかった）
                    // ため、実物のタブバー項目のタイトルも
                    // 直接消す
                    .background {
                        TabBarTitleHider(
                            enabled: isLiquidGlassTabBar)
                            .frame(width: 0, height: 0)
                    }
                    // 既存／公式風（iOS 26）では自前タブバーを
                    // 下端に敷く。safeAreaInsetはTabView内へ
                    // 伝わらないため、コンテンツはバーの後ろを
                    // スクロールし、末尾余白は各画面側で足す
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if showCustomBar {
                            Group {
                                if useOfficialTabBar {
                                    officialTabBar
                                } else {
                                    classicTabBar
                                }
                            }
                            // 再生画面の展開中は自前タブバーも
                            // 消す（再生画面の背景の上にバー
                            // だけ残らないように）
                            .modifier(
                                MusicPlayerExpansionFadeModifier(
                                    nowPlaying:
                                        musicState.nowPlaying,
                                    enabled: session.isMusicTrack
                                        && session.currentVideo
                                            != nil))
                        }
                    }
                }
            }
            .tint(Color.white)
            .onReceive(NotificationCenter.default.publisher(
                for: .ytPlayerRateWarning)) { note in
                let count = note.userInfo?["count"] as? Int ?? 0
                playerRateWarning =
                    "直近1時間のplayerリクエストが\(count)回です。"
                    + "bot判定の目安（約1000回/時）に近づいています。"
            }
            .alert("botリスク警告",
                   isPresented: Binding(
                       get: { playerRateWarning != nil },
                       set: { if !$0 { playerRateWarning = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(playerRateWarning ?? "")
            }

            // Musicの再生バー／再生画面等。タブ中身は
            // TabView側にあり、ここはその上に重ねる分だけ
            MusicView(isPresented: $musicPresented,
                      player: session.player,
                      state: musicState,
                      part: .chrome)
                .environmentObject(session)
                .zIndex(5)

            // 通信量HUDは再生画面より手前に置く
            // （再生中の通信量を見るため）。
            // 左上基準のoffsetで位置を持ち、指で移動できる
            if requestTickerEnabled {
                RequestTickerView()
                    .padding(.top, 44)
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity,
                           alignment: .topLeading)
                    .zIndex(31)
            }
            if trafficHUDEnabled {
                TrafficHUDView(player: session.player)
                    .frame(maxWidth: .infinity,
                           maxHeight: .infinity,
                           alignment: .topLeading)
                    .zIndex(30)
            }

            // スペースモード切替専用演出。最前面で
            // タップも吸収し、フラッシュの瞬間に
            // 下のUIが切り替わる
            if let target = spaceTransitionTarget {
                SpaceModeTransitionOverlay(
                    target: target,
                    startDate: spaceTransitionStart,
                    duration: spaceTransitionDuration,
                    reduceMotion: reduceMotion)
                    .zIndex(40)
                    .transition(.identity)
            }

        }
        .background(spaceMode ? Color.black
                    : YTColor.background)
        .preferredColorScheme(spaceMode ? .dark : nil)
        .environmentObject(session)
        .environment(\.playbackSessionRef, session)
        .onAppear {
            // ショートカットの再生／一時停止が直接触れるよう登録
            shortcutCenter.session = session
            shortcutCenter.noteRootAppeared()
            syncGalaxyMapVisible()
        }
        .onChange(of: spaceMode) { _, _ in
            // ONにしたら全体表示の自由航行から始める。
            // OFFでは従来タブへそのまま戻る
            focusedSystem = nil
            syncGalaxyMapVisible()
        }
        .onChange(of: focusedSystem) { _, newValue in
            if let index = newValue {
                // 別の星系へ移る時は詳細を閉じる（詳細は
                // 開いた星系の中身の上に重なっているため）。
                // musicNav.tabの変更でホーム／ライブラリ
                // 取得の既存トリガーがそのまま働く
                if index != musicNav.tab {
                    musicNav.openedList = nil
                    musicNav.openedTracks = []
                }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    musicNav.tab = index
                }
            } else {
                // 検索キーボードを出したまま離脱しない
                UIApplication.shared.sendAction(
                    #selector(
                        UIResponder.resignFirstResponder),
                    to: nil, from: nil, for: nil)
            }
            syncGalaxyMapVisible()
        }
        .onChange(of: spaceSwitchCenter.pendingTarget) {
            _, target in
            guard let target else { return }
            startSpaceModeTransition(to: target)
        }
        .onOpenURL { url in
            // Musicウィジェットのタップ（ytlitemusic://music）。
            // 曲があれば再生画面を開く
            guard url.scheme == AppVariant.urlScheme,
                  url.host == "music" else { return }
            if session.isMusicTrack,
               session.currentVideo != nil {
                session.requestMusicNowPlaying()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            AppVisibility.setActive(phase == .active)
            guard phase == .background else { return }
            if !Settings.backgroundPlayback {
                // バックグラウンド再生OFFなら一時停止
                session.player.pause()
            }
            // バックグラウンド再生ONなら音声だけ継続
        }
        // アカウント情報の取得（設定のアカウント表示等で使う。
        // 応答キャッシュ600秒）
        .task(id: tabContentDeferred) {
            // ショートカット再生開始まではアカウント取得も
            // 後回しにする（解放後に取り直す）
            guard !tabContentDeferred else { return }
            if Settings.isLoggedIn {
                _ = await InnerTubeData().account()
            }
        }
        .task(id: shortcutCenter.deferTabContent) {
            // 再生が始まらないままタブ中身を出し続けない
            // よう、上限時間で生成を解放する
            guard shortcutCenter.deferTabContent else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            shortcutCenter.releaseTabDeferral()
        }
    }
}


/// Liquid Glass時にシステムタブバーのラベル文字を消す。
/// SwiftUI側のタブラベルをアイコンのみにしても、UIKit側に
/// 一度作られたタブ項目のタイトルは残ることがあるため、
/// 実物のUITabBarを探して項目のタイトルを直接消す。
/// 既存デザインではシステムタブバー自体を隠して自前バーに
/// 替えるので、タイトルを戻す必要はない。旧iOSでは
/// enabledが常にfalseで何もしない
private struct TabBarTitleHider: UIViewRepresentable {
    var enabled: Bool

    /// 予約中の走査。更新のたびに全階層走査を3回分
    /// 積まないよう、前回分を取り消してから予約する
    final class Coordinator {
        var pending: [DispatchWorkItem] = []

        func cancelPending() {
            pending.forEach { $0.cancel() }
            pending = []
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        apply(from: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        apply(from: view, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ view: UIView,
                                coordinator: Coordinator) {
        coordinator.cancelPending()
    }

    private func apply(from view: UIView,
                       coordinator: Coordinator) {
        coordinator.cancelPending()
        guard enabled else { return }
        // タブバーがまだ階層に入っていない／項目が作り直された
        // 直後の場合があるため、見つからない・タイトルが
        // 残っていた時だけ少し置いてもう一度当てる。
        // 既に消えている通常時は走査1回で終わる
        schedule(from: view, coordinator: coordinator,
                 delay: 0, retry: true)
    }

    private func schedule(from view: UIView,
                          coordinator: Coordinator,
                          delay: TimeInterval, retry: Bool) {
        let work = DispatchWorkItem { [weak view] in
            guard let view else { return }
            guard let window = view.window,
                  let tabBar = Self.findTabBar(in: window)
            else {
                if retry {
                    schedule(from: view,
                             coordinator: coordinator,
                             delay: 0.35, retry: false)
                }
                return
            }
            var hadTitle = false
            for item in tabBar.items ?? [] {
                if item.title != nil {
                    item.title = nil
                    hadTitle = true
                }
            }
            if retry, hadTitle {
                schedule(from: view, coordinator: coordinator,
                         delay: 0.35, retry: false)
            }
        }
        coordinator.pending.append(work)
        DispatchQueue.main.asyncAfter(
            deadline: .now() + delay, execute: work)
    }

    private static func findTabBar(in view: UIView) -> UITabBar? {
        if let tabBar = view as? UITabBar {
            return tabBar
        }
        for subview in view.subviews {
            if let tabBar = findTabBar(in: subview) {
                return tabBar
            }
        }
        return nil
    }
}

/// 公式風Liquid Glassタブバー本体。ドラッグ状態と実験設定の
/// 購読をこのビューに閉じ、指追従・設定変更でRootView全体
/// （タブ中身含む）が再評価されないようにする
private struct OfficialTabBarView: View {
    let items: [(icon: String, label: String)]
    let displaySelected: Int
    let onTap: (Int) -> Void
    @Environment(\.colorScheme) private var colorScheme
    // 公式風タブバー実験設定（設定→その他→実験）。
    // AppStorageで直接監視し、変更を即時反映する
    @AppStorage(Settings.officialTabDarkTintKey)
    private var officialTabDarkTint = YTExperimentDefaults.officialTabDarkTint
    @AppStorage(Settings.officialTabDarkGlossTopKey)
    private var officialTabDarkGlossTop = YTExperimentDefaults.officialTabDarkGlossTop
    @AppStorage(Settings.officialTabDarkGlossMiddleKey)
    private var officialTabDarkGlossMiddle = YTExperimentDefaults.officialTabDarkGlossMiddle
    @AppStorage(Settings.officialTabDarkGlossBottomKey)
    private var officialTabDarkGlossBottom = YTExperimentDefaults.officialTabDarkGlossBottom
    @AppStorage(Settings.officialTabDarkRimTopKey)
    private var officialTabDarkRimTop = YTExperimentDefaults.officialTabDarkRimTop
    @AppStorage(Settings.officialTabDarkRimMiddleKey)
    private var officialTabDarkRimMiddle = YTExperimentDefaults.officialTabDarkRimMiddle
    @AppStorage(Settings.officialTabDarkRimBottomKey)
    private var officialTabDarkRimBottom = YTExperimentDefaults.officialTabDarkRimBottom
    @AppStorage(Settings.officialTabDarkPillKey)
    private var officialTabDarkPill = YTExperimentDefaults.officialTabDarkPill
    @AppStorage(Settings.officialTabDarkPillRimKey)
    private var officialTabDarkPillRim = YTExperimentDefaults.officialTabDarkPillRim
    @AppStorage(Settings.officialTabDarkShadowKey)
    private var officialTabDarkShadow = YTExperimentDefaults.officialTabDarkShadow
    @AppStorage(Settings.officialTabLightTintKey)
    private var officialTabLightTint = YTExperimentDefaults.officialTabLightTint
    @AppStorage(Settings.officialTabLightGlossTopKey)
    private var officialTabLightGlossTop = YTExperimentDefaults.officialTabLightGlossTop
    @AppStorage(Settings.officialTabLightGlossMiddleKey)
    private var officialTabLightGlossMiddle = YTExperimentDefaults.officialTabLightGlossMiddle
    @AppStorage(Settings.officialTabLightGlossBottomKey)
    private var officialTabLightGlossBottom = YTExperimentDefaults.officialTabLightGlossBottom
    @AppStorage(Settings.officialTabLightRimTopKey)
    private var officialTabLightRimTop = YTExperimentDefaults.officialTabLightRimTop
    @AppStorage(Settings.officialTabLightRimMiddleKey)
    private var officialTabLightRimMiddle = YTExperimentDefaults.officialTabLightRimMiddle
    @AppStorage(Settings.officialTabLightRimBottomKey)
    private var officialTabLightRimBottom = YTExperimentDefaults.officialTabLightRimBottom
    @AppStorage(Settings.officialTabLightPillKey)
    private var officialTabLightPill = YTExperimentDefaults.officialTabLightPill
    @AppStorage(Settings.officialTabLightPillRimKey)
    private var officialTabLightPillRim = YTExperimentDefaults.officialTabLightPillRim
    @AppStorage(Settings.officialTabLightShadowKey)
    private var officialTabLightShadow = YTExperimentDefaults.officialTabLightShadow
    @AppStorage(Settings.officialTabSaturationKey)
    private var officialTabSaturation = YTExperimentDefaults.officialTabSaturation
    @AppStorage(Settings.officialTabRimWidthKey)
    private var officialTabRimWidth = YTExperimentDefaults.officialTabRimWidth
    @AppStorage(Settings.officialTabPillRimWidthKey)
    private var officialTabPillRimWidth = YTExperimentDefaults.officialTabPillRimWidth
    @AppStorage(Settings.officialTabInactiveIconOpacityKey)
    private var officialTabInactiveIconOpacity = YTExperimentDefaults.officialTabInactiveIconOpacity
    /// 公式風タブバーを指で押さえている／横スライド中か。
    /// 選択ピルが指位置へ追従し、離した位置のタブで確定する
    @State private var officialTabDragging = false
    /// スライド中の選択ピル中心x（バー内座標）。nilなら
    /// 選択中タブの中心に置く
    @State private var officialTabDragCenterX: CGFloat?
    /// 公式風タブバーの選択ピルが今置かれているタブ。
    /// 画面の中身はスライドさせず即時切替にし、ピルだけを
    /// 旧タブ位置から新タブ位置へタブ順の方向
    /// （右のタブへは右へ、左のタブへは左へ）滑らせるため、
    /// 選択状態とは分けて保持する
    @State private var officialPillIndex = 0

    init(items: [(icon: String, label: String)],
         displaySelected: Int,
         onTap: @escaping (Int) -> Void) {
        self.items = items
        self.displaySelected = displaySelected
        self.onTap = onTap
        // バーが作り直された時（デザイン切替等）もピルを
        // 現在の選択位置から始める
        _officialPillIndex = State(initialValue: displaySelected)
    }

    /// バーのアイコン
    private func tabIcon(icon: String,
                         iconSize: CGFloat,
                         weight: Font.Weight = .regular)
        -> some View {
        Image(systemName: icon)
            .font(.system(size: iconSize, weight: weight))
    }

    /// 実験設定の値を表示範囲内へ収める（保存値が範囲外でも
    /// 色や線幅が破綻しないようにする）
    private func officialTabValue(_ value: Double,
                                  _ range: ClosedRange<Double>)
        -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    var body: some View {
        let dark = colorScheme == .dark
        return GeometryReader { geo in
            let count = max(items.count, 1)
            let spacing: CGFloat = 2
            let itemWidth = (geo.size.width - 20
                - spacing * CGFloat(count - 1))
                / CGFloat(count)
            let step = itemWidth + spacing
            let firstCenter = 10 + itemWidth / 2
            let lastCenter = firstCenter
                + step * CGFloat(count - 1)
            // ピル位置は選択状態でなくofficialPillIndexで
            // 決める。選択切替はアニメーション無し（画面を
            // スライドさせない）でも、ピルだけ旧位置から
            // 新位置へタブ順の方向に滑る
            let pillIndex = min(max(officialPillIndex, 0),
                                count - 1)
            let pillCenterX = officialTabDragCenterX
                ?? (firstCenter
                    + step * CGFloat(pillIndex))
            // 指位置に一番近いタブ（スライド中の強調と
            // 離した時の確定先）
            let nearestIndex = min(
                max(Int(((pillCenterX - firstCenter) / step)
                            .rounded()), 0),
                count - 1)
            let activeIndex = officialTabDragging
                ? nearestIndex : displaySelected
            ZStack {
                // ガラス面＋光沢。アイコンの下に敷くため、
                // 光沢グラデーションでアイコンが洗われない
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .ytGlassCapsule(
                        fallback: Color.black.opacity(0.45),
                        interactive: true,
                        officialTabBar: true,
                        officialTabBarTintOpacity:
                            officialTabValue(
                                dark ? officialTabDarkTint
                                     : officialTabLightTint,
                                0...0.9))
                    .saturation(officialTabValue(
                        officialTabSaturation, 0.5...2))
                    // 乗算の薄いグレーを重ねたらバー全体が
                    // 真っ白になった（ガラスの背景ぼかしは
                    // 同じ合成グループに無く、乗算先が背景に
                    // ならなかった）ため外した。暗くするのは
                    // clearガラス＋tintだけに任せる
                    .overlay {
                        Capsule().fill(LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(
                                          officialTabValue(
                                              dark
                                              ? officialTabDarkGlossTop
                                              : officialTabLightGlossTop,
                                              0...0.5)),
                                      location: 0),
                                .init(color: Color.white.opacity(
                                          officialTabValue(
                                              dark
                                              ? officialTabDarkGlossMiddle
                                              : officialTabLightGlossMiddle,
                                              0...0.5)),
                                      location: 0.30),
                                .init(color: Color.clear,
                                      location: 0.60),
                                .init(color: Color.black.opacity(
                                          officialTabValue(
                                              dark
                                              ? officialTabDarkGlossBottom
                                              : officialTabLightGlossBottom,
                                              0...0.5)),
                                      location: 1),
                            ],
                            startPoint: .top,
                            endPoint: .bottom))
                    }
                    .overlay {
                        // 縁ハイライト（リムライト）。画像通り
                        // 細く薄くし、白枠に見せない
                        Capsule().stroke(LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(
                                          officialTabValue(
                                              dark
                                              ? officialTabDarkRimTop
                                              : officialTabLightRimTop,
                                              0...0.9)),
                                      location: 0),
                                .init(color: Color.white.opacity(
                                          officialTabValue(
                                              dark
                                              ? officialTabDarkRimMiddle
                                              : officialTabLightRimMiddle,
                                              0...0.9)),
                                      location: 0.45),
                                .init(color: Color.white.opacity(
                                          officialTabValue(
                                              dark
                                              ? officialTabDarkRimBottom
                                              : officialTabLightRimBottom,
                                              0...0.9)),
                                      location: 1),
                            ],
                            startPoint: .top,
                            endPoint: .bottom),
                            lineWidth: CGFloat(
                                officialTabValue(
                                    officialTabRimWidth, 0...3)))
                    }
                    .shadow(
                        color: Color.black.opacity(
                            officialTabValue(
                                dark ? officialTabDarkShadow
                                     : officialTabLightShadow,
                                0...0.6)),
                        radius: 10, y: 3)
                // 選択ピル。スライド中は指中心へそのまま
                // 追従し、少しだけ膨らむ。離すと確定先の
                // 中心へバネで収まる
                Capsule()
                    .fill(dark
                          ? Color.white.opacity(
                              officialTabValue(
                                  officialTabDarkPill, 0...0.5))
                          : Color.black.opacity(
                              officialTabValue(
                                  officialTabLightPill, 0...0.5)))
                    .overlay {
                        Capsule().stroke(
                            Color.white.opacity(
                                officialTabValue(
                                    dark
                                    ? officialTabDarkPillRim
                                    : officialTabLightPillRim,
                                    0...0.5)),
                            lineWidth: CGFloat(
                                officialTabValue(
                                    officialTabPillRimWidth,
                                    0...3)))
                    }
                    .frame(width: min(step * 1.16, 104),
                           height: 44)
                    .scaleEffect(
                        x: officialTabDragging ? 1.03 : 1,
                        y: officialTabDragging ? 1.05 : 1)
                    .offset(x: pillCenterX - geo.size.width / 2)
                    .animation(
                        officialTabDragging
                            ? Animation?.none
                            : Animation.spring(
                                response: 0.35,
                                dampingFraction: 0.85),
                        value: pillCenterX)
                    .allowsHitTesting(false)
                HStack(spacing: spacing) {
                    ForEach(Array(items.enumerated()),
                            id: \.offset) { index, item in
                        // タップ確定は既存デザインと同じButtonで
                        // 受ける。DragGestureのonEndedだけで受けると
                        // スクロール中の再タップを取りこぼし、
                        // 最上部へ戻らなかった。スライド確定は
                        // 下の同時DragGestureが受け、重複は
                        // タップ処理側で弾く
                        Button {
                            onTap(index)
                        } label: {
                        tabIcon(
                            icon: item.icon,
                            iconSize: 20,
                            weight: .medium)
                            .foregroundColor(
                                dark ? Color.white
                                     : YTColor.primaryText)
                            .opacity(activeIndex == index
                                     ? 1
                                     : officialTabValue(
                                         officialTabInactiveIconOpacity,
                                         0...1))
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            item.label.isEmpty
                                ? L("作成") : item.label)
                        .accessibilityAddTraits(
                            displaySelected == index
                                ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 10)
                .animation(.easeInOut(duration: 0.15),
                           value: activeIndex)
            }
            .frame(height: 50)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        // タップ（ほぼ動かない）ではピルを
                        // 指位置へ飛ばさない。離した時に旧タブ
                        // 位置から確定先へ滑らせる。実際に
                        // 横へ動かした時だけ指に追従する
                        guard abs(value.translation.width) > 6
                        else { return }
                        officialTabDragging = true
                        officialTabDragCenterX = min(
                            max(value.location.x, firstCenter),
                            lastCenter)
                    }
                    .onEnded { value in
                        // バーから大きく外れて離したら
                        // 確定せず、ピルは元のタブへ戻る
                        let cancelled = value.location.y < -24
                            || value.location.y > 74
                        let index = min(
                            max(Int(((value.location.x
                                      - firstCenter) / step)
                                        .rounded()), 0),
                            count - 1)
                        let wasDragging = officialTabDragging
                        officialTabDragging = false
                        officialTabDragCenterX = nil
                        // ほぼ動かないタップはButton側で確定済み。
                        // ここでは実際に滑らせた時だけ確定する
                        if !cancelled, wasDragging {
                            // ピルは確定先へタブ順の方向に滑らせる
                            let target = index
                            withAnimation(.spring(
                                response: 0.35,
                                dampingFraction: 0.85)) {
                                officialPillIndex = target
                            }
                            onTap(index)
                        }
                    })
        }
        .frame(height: 50)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        // バー以外の経路（システムタブバー等）で選択が
        // 変わった時も、ピルを旧位置から新位置へ滑らせる
        .onChange(of: displaySelected) { _, newValue in
            guard officialPillIndex != newValue else { return }
            withAnimation(.spring(response: 0.35,
                                  dampingFraction: 0.85)) {
                officialPillIndex = newValue
            }
        }
    }

}

/// 左上ロゴ（赤い円＋再生三角）
struct ModeLogoView: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 1.0, green: 0.0, blue: 0.0))
                .frame(width: 28, height: 28)
            Image(systemName: "play.fill")
                .font(.system(size: 12))
                .foregroundColor(.white)
                .offset(x: 1)
        }
        .frame(width: 34, height: 28)
    }
}

/// 左上ロゴの文字
struct ModeLogoTextView: View {
    var text: String
    var color: Color

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 22, weight: .bold))
            .tracking(-0.5)
            .foregroundColor(color)
            .lineLimit(1)
    }
}
