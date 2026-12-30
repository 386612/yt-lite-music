import Foundation

/// アプリが前面（scenePhase == .active）かどうか。
/// バックグラウンド再生中に見えない処理（ライブチャット
/// 取得・弾幕・リプレイ追従）を止めるための共有状態。
/// RootViewのscenePhase変化で更新する
@MainActor
enum AppVisibility {
    private(set) static var isActive = true

    static func setActive(_ active: Bool) {
        isActive = active
    }

    /// 前面に戻るまで待つ。1秒間隔の確認だけなので
    /// バックグラウンド中の負荷はほぼ無い
    static func waitUntilActive() async {
        while !isActive, !Task.isCancelled {
            try? await Task.sleep(
                nanoseconds: 1_000_000_000)
        }
    }
}

/// 永続化データがデコードできない場合の退避。
/// 空データとして扱って次の保存で上書きすると、破損した
/// 記録を復旧する手がかりまで失われるため、初回だけ
/// 別キーへそのまま残す
enum PersistedDataGuard {
    static func backupCorrupt(key: String, data: Data) {
        let backupKey = key + ".corruptBackup"
        // 2回目以降の破損も、内容が違えば退避を更新する
        guard UserDefaults.standard.data(forKey: backupKey) != data
        else { return }
        UserDefaults.standard.set(data, forKey: backupKey)
    }

    /// 本体を消去する時は退避分も消す
    /// （履歴等の写しを残し続けないため）
    static func removeBackup(key: String) {
        UserDefaults.standard.removeObject(
            forKey: key + ".corruptBackup")
    }
}

// MARK: - 設定

extension Notification.Name {
    /// 自動PiP／バックグラウンド再生設定の変更。
    /// PlaybackSessionがPiPコントローラの生成／破棄に使う
    static let ytPiPSettingChanged =
        Notification.Name("ytlite.piPSettingChanged")
    /// オフラインモード設定の変更。MusicCacheStoreが
    /// isOffline（圏外判定との合成）の更新に使う
    static let ytOfflineModeChanged =
        Notification.Name("ytlite.offlineModeChanged")
    static let ytPlayerRateWarning =
        Notification.Name("ytlite.playerRateWarning")
}

enum Settings {
    private static let guestVisitorDataKey =
        "ytlite.guestVisitorData"
    /// visitorDataの読み書きを直列化する
    private static let visitorDataLock = NSLock()

    // MARK: bot対策（設定でオンオフ可能）

    private static func botFlag(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil
            || UserDefaults.standard.bool(forKey: key)
    }

    /// playerリクエストのレート制限（デフォルトON）
    static var rateLimitEnabled: Bool {
        get { botFlag("ytlite.bot.rateLimit") }
        set { UserDefaults.standard.set(newValue, forKey: "ytlite.bot.rateLimit") }
    }

    /// bot判定時のクールダウン（デフォルトON）
    static var cooldownEnabled: Bool {
        get { botFlag("ytlite.bot.cooldown") }
        set { UserDefaults.standard.set(newValue, forKey: "ytlite.bot.cooldown") }
    }

    /// ショート先読み抑制（デフォルトON。OFFで先読みを即時・間隔なしに）
    static var prefetchSuppressionEnabled: Bool {
        get { botFlag("ytlite.bot.prefetchSuppression") }
        set { UserDefaults.standard.set(
            newValue, forKey: "ytlite.bot.prefetchSuppression") }
    }

    /// マイページタブに表示するアカウントアイコンのURL。
    /// アカウント取得成功時に更新し、次回起動時も取得完了を
    /// 待たずにタブへ出せるよう保持する。ログアウトして
    /// ログイン手段が無くなったら空に戻す
    static let accountAvatarURLKey = "ytlite.accountAvatarURL"
    static var accountAvatarURL: String {
        get { UserDefaults.standard.string(
            forKey: accountAvatarURLKey) ?? "" }
        set { UserDefaults.standard.set(
            newValue, forKey: accountAvatarURLKey) }
    }

    /// 診断ラッパーのgetterは前置（時刻・版）なしの本文を
    /// 返す。Diag.value（表示用・前置付き／未記録は「未取得」）
    /// を返すと isEmpty・hasPrefix・contains・+= の判定が
    /// 壊れるため。表示側はDiag.valueを直接使う
    private static func diagBody(_ key: String) -> String {
        Diag.body(key) ?? ""
    }
    private static func setDiagBody(
        _ key: String, _ value: String) {
        Diag.record(key, value)
    }

    /// アカウント取得の診断（切り分け用。設定画面に小さく表示）
    static var accountDebug: String {
        get { diagBody(Diag.account) }
        set { setDiagBody(Diag.account, newValue) }
    }

    /// ホーム取得元の診断（TVおすすめか検索代替か。設定画面に表示）
    static var playbackDebug: String {
        get { diagBody(Diag.playback) }
        set { setDiagBody(Diag.playback, newValue) }
    }

    /// プレイリスト取得診断（ソースごとのHTTP状態・応答サイズ・
    /// 拾えた件数・renderer集計。タイトルやIDは含めない）
    static var playlistDebug: String {
        get { diagBody(Diag.playlist) }
        set { setDiagBody(Diag.playlist, newValue) }
    }

    /// Musicいいねした曲のTV文脈取得診断（デバイスコード
    /// ログイン時の試行結果。タイトル・IDは含めない）
    static var musicLikedDebug: String {
        get { diagBody(Diag.musicLiked) }
        set { setDiagBody(Diag.musicLiked, newValue) }
    }

    /// Music曲一覧取得診断（経路・ページ数・件数。
    /// タイトル・IDは含めない）
    static var musicTracksDebug: String {
        get { diagBody(Diag.musicTracks) }
        set { setDiagBody(Diag.musicTracks, newValue) }
    }

    /// Music再生候補・キャッシュ取得の失敗理由診断
    /// （候補形式・pot有無・HTTP状態・取得位置。
    /// タイトル・ID・トークン値は含めない）
    static var musicStreamDebug: String {
        get { diagBody(Diag.musicStream) }
        set { setDiagBody(Diag.musicStream, newValue) }
    }
    static var musicCacheDebug: String {
        get { diagBody(Diag.musicCache) }
        set { setDiagBody(Diag.musicCache, newValue) }
    }

    /// Metalレイヤー（膜・星空背景）のMetal HUD表示
    /// （設定→その他、デフォルトOFF）。
    /// HUDはレイヤー単位の設定のため、全Metalレイヤーに
    /// developerHUDPropertiesのmodeを適用する
    /// （ONで"default"、OFFで"disabled"）
    static let metalHUDEnabledKey = "ytlite.metalHUD"

    /// 通信量HUD表示（設定→診断、デフォルトOFF）。
    /// 指で移動でき、位置は別キーで保存する
    /// リクエスト履歴記録（設定→診断、デフォルトOFF）。
    /// bot判定の材料用に時刻・種別・結果だけ残す
    static let requestHistoryEnabledKey =
        "ytlite.requestHistory"

    /// リアルタイム通信表示HUD（設定→診断→通信、
    /// デフォルトOFF）。リクエスト名を流す
    static let requestTickerEnabledKey =
        "ytlite.requestTicker"

    static let trafficHUDEnabledKey = "ytlite.trafficHUD"

    // MARK: OAuth トークン（デバイスコード方式ログイン）

    private static let oauthAccessTokenKey = "ytlite.oauthAccessToken"
    private static let oauthRefreshTokenKey = "ytlite.oauthRefreshToken"
    private static let oauthTokenExpiryKey = "ytlite.oauthTokenExpiry"

    static var oauthAccessToken: String {
        get { SecureStore.string(forKey: oauthAccessTokenKey) }
        set { SecureStore.setString(newValue, forKey: oauthAccessTokenKey) }
    }

    static var oauthRefreshToken: String {
        get { SecureStore.string(forKey: oauthRefreshTokenKey) }
        set {
            SecureStore.setString(newValue, forKey: oauthRefreshTokenKey)
            oauthStateLock.lock()
            cachedIsLoggedIn = !newValue.isEmpty
            oauthStateLock.unlock()
        }
    }

    /// ログイン状態・トークン期限の読み取りキャッシュ。
    /// リクエストや診断記録のたびにKeychain／UserDefaultsを
    /// 読まないためのもの。書き込みはこのenum経由のみ
    /// （oauthRefreshToken／oauthTokenExpiryのsetter）で、
    /// setterでキャッシュも更新する
    private static let oauthStateLock = NSLock()
    private static var cachedIsLoggedIn: Bool?
    private static var cachedTokenExpiry: Date?

    /// アクセストークンの有効期限
    static var oauthTokenExpiry: Date {
        get {
            oauthStateLock.lock()
            defer { oauthStateLock.unlock() }
            if let cachedTokenExpiry { return cachedTokenExpiry }
            let expiry = Date(timeIntervalSince1970:
                UserDefaults.standard.double(
                    forKey: oauthTokenExpiryKey))
            cachedTokenExpiry = expiry
            return expiry
        }
        set {
            UserDefaults.standard.set(newValue.timeIntervalSince1970,
                                      forKey: oauthTokenExpiryKey)
            oauthStateLock.lock()
            cachedTokenExpiry = newValue
            oauthStateLock.unlock()
        }
    }

    static func clearOAuthTokens() {
        oauthAccessToken = ""
        oauthRefreshToken = ""
        oauthTokenExpiry = Date(timeIntervalSince1970: 0)
    }

    /// ログイン済みか（デバイスコードかCookieのどちらか）。
    /// 画面・個人向け取得の判定はこれを使う。書き込み等
    /// デバイスコード必須の判定はoauthLoggedInを使う
    static var isLoggedIn: Bool {
        oauthLoggedIn || CookieAuth.isLoggedIn
    }

    /// デバイスコード方式でログイン済みか。
    /// refresh tokenの有無をキャッシュし、判定のたびに
    /// Keychain（SecureStore）を読まない。初回だけ読み、
    /// 以後はoauthRefreshTokenのsetterで更新する
    static var oauthLoggedIn: Bool {
        oauthStateLock.lock()
        defer { oauthStateLock.unlock() }
        if let cachedIsLoggedIn { return cachedIsLoggedIn }
        let loggedIn = !oauthRefreshToken.isEmpty
        cachedIsLoggedIn = loggedIn
        return loggedIn
    }

    // MARK: visitorData（ゲスト専用）

    /// ゲスト経路（VISIONOS player、ゲスト
    /// データ取得・Music）専用。
    /// 認証付きリクエストには付けない
    /// 読み取りキャッシュ（nil=未読）。リクエストのたびに
    /// UserDefaultsを読まない。書き込みはこのenum経由のみ
    private static var cachedGuestVisitorData: String?

    static var guestVisitorData: String {
        get {
            visitorDataLock.lock()
            defer { visitorDataLock.unlock() }
            if let cachedGuestVisitorData {
                return cachedGuestVisitorData
            }
            let value = UserDefaults.standard.string(
                forKey: guestVisitorDataKey) ?? ""
            cachedGuestVisitorData = value
            return value
        }
        set {
            visitorDataLock.lock()
            UserDefaults.standard.set(
                newValue, forKey: guestVisitorDataKey)
            cachedGuestVisitorData = newValue
            visitorDataLock.unlock()
        }
    }

    /// 空の場合のみ保存する。取得のたびに上書きすると
    /// 同一IPから大量の別visitorに見え、bot判定の原因に
    /// なるため、最初に取得した1つを使い続ける
    static func storeVisitorDataIfEmpty(_ value: String) {
        guard !value.isEmpty else { return }
        visitorDataLock.lock()
        defer { visitorDataLock.unlock() }
        if cachedGuestVisitorData == nil {
            cachedGuestVisitorData = UserDefaults.standard
                .string(forKey: guestVisitorDataKey) ?? ""
        }
        if cachedGuestVisitorData?.isEmpty == true {
            UserDefaults.standard.set(
                value, forKey: guestVisitorDataKey)
            cachedGuestVisitorData = value
        }
    }


    /// テーマ（"system" / "light" / "dark"、デフォルトはダーク＝公式寄せ）
    static let themeModeKey = "ytlite.themeMode"

    /// デザイン（true=Liquid Glass / false=既存、デフォルトはLiquid Glass。
    /// iOS 26未満ではONでも従来の半透明黒フォールバックになる）
    static let liquidGlassKey = "ytlite.liquidGlass"
    /// 間奏表示（"off" / "dots" / "bar"、デフォルトはドット）
    static let interludeStyleKey = "ytlite.interludeStyle"
    /// オフラインモード（デフォルトOFF）。ONの間は
    /// YTLite／Music共通で通信を止め、キャッシュ済みの
    /// 内容だけで表示・再生する。送信側の遮断は
    /// InnerTubeTransport.sendJSONとAppNetwork.data、
    /// 圏外判定への合成はMusicCacheStore.isOffline
    static let offlineModeKey = "ytlite.offlineMode"
    static var offlineModeEnabled: Bool {
        get {
            UserDefaults.standard.bool(forKey: offlineModeKey)
        }
        set {
            UserDefaults.standard.set(
                newValue, forKey: offlineModeKey)
            NotificationCenter.default.post(
                name: .ytOfflineModeChanged, object: nil)
        }
    }
    static let imagelessEmojiKey = "ytlite.customEmoji"
    static let skipDelayKey = "ytlite.skipDelay"
    static let skipSpacingKey = "ytlite.skipSpacing"
    static let skipMoveDelayKey = "ytlite.skipMoveDelay"
    static let skipMoveSpeedKey = "ytlite.skipMoveSpeed"
    static let skipInnerFadeDurationKey = "ytlite.skipInnerFadeDuration"
    static let skipEdgeFadeStartKey = "ytlite.skipEdgeFadeStart"
    static let skipEdgeFadeDurationKey = "ytlite.skipEdgeFadeDuration"

    /// Liquid Glassの透明感（"standard"=regular＋黒0.3 tint、
    /// "black015"=黒0.15、"black01"=黒0.1、"none"=regularで
    /// tintなし、"clear"=clear。デフォルトは従来のstandard。
    /// 適用先はアプリが自前で敷くガラス（ボタン・ピル等）だけで、
    /// システムのタブバー／ツールバー／シートのガラスは
    /// APIで透明感を変えられないため対象外）
    static let liquidGlassTransparencyKey =
        "ytlite.liquidGlassTransparency"

    // MARK: 公式風タブバー実験設定（設定→その他→実験）

    /// 公式風タブバーの色・透明度・太さ。値はAppStorageで
    /// 直接監視し、設定画面で変えたらタブバーへ即時反映する。
    /// 初期値は実験設定追加時点の見た目と一致させる
    static let skipDurationKey = "ytlite.skipDuration"
    static let officialTabDarkTintKey =
        "ytlite.officialTab.darkTint"
    static let officialTabDarkGlossTopKey =
        "ytlite.officialTab.darkGlossTop"
    static let officialTabDarkGlossMiddleKey =
        "ytlite.officialTab.darkGlossMiddle"
    static let officialTabDarkGlossBottomKey =
        "ytlite.officialTab.darkGlossBottom"
    static let officialTabDarkRimTopKey =
        "ytlite.officialTab.darkRimTop"
    static let officialTabDarkRimMiddleKey =
        "ytlite.officialTab.darkRimMiddle"
    static let officialTabDarkRimBottomKey =
        "ytlite.officialTab.darkRimBottom"
    static let officialTabDarkPillKey =
        "ytlite.officialTab.darkPill"
    static let officialTabDarkPillRimKey =
        "ytlite.officialTab.darkPillRim"
    static let officialTabDarkShadowKey =
        "ytlite.officialTab.darkShadow"
    static let officialTabLightTintKey =
        "ytlite.officialTab.lightTint"
    static let officialTabLightGlossTopKey =
        "ytlite.officialTab.lightGlossTop"
    static let officialTabLightGlossMiddleKey =
        "ytlite.officialTab.lightGlossMiddle"
    static let officialTabLightGlossBottomKey =
        "ytlite.officialTab.lightGlossBottom"
    static let officialTabLightRimTopKey =
        "ytlite.officialTab.lightRimTop"
    static let officialTabLightRimMiddleKey =
        "ytlite.officialTab.lightRimMiddle"
    static let officialTabLightRimBottomKey =
        "ytlite.officialTab.lightRimBottom"
    static let officialTabLightPillKey =
        "ytlite.officialTab.lightPill"
    static let officialTabLightPillRimKey =
        "ytlite.officialTab.lightPillRim"
    static let officialTabLightShadowKey =
        "ytlite.officialTab.lightShadow"
    static let officialTabSaturationKey =
        "ytlite.officialTab.saturation"
    static let officialTabRimWidthKey =
        "ytlite.officialTab.rimWidth"
    static let officialTabPillRimWidthKey =
        "ytlite.officialTab.pillRimWidth"
    static let officialTabInactiveIconOpacityKey =
        "ytlite.officialTab.inactiveIconOpacity"


    private static let historyPausedKey = "ytlite.historyPaused"
    private static func migrateHistoryPausedIfNeeded() {
        guard UserDefaults.standard.bool(forKey: historyPausedKey)
        else { return }
        UserDefaults.standard.set(false, forKey: "ytlite.localHistory")
        UserDefaults.standard.set(false, forKey: "ytlite.serverHistory")
        UserDefaults.standard.removeObject(forKey: historyPausedKey)
    }


    /// サーバー履歴への記録（デフォルトON）。再生自体はVISIONOS
    /// ゲストのままで、視聴記録（videostats）だけTV＋OAuth
    /// player応答のtrackingで送ってYouTube側の履歴に残す。
    /// OAuth未ログイン時は送らない
    static var serverHistoryEnabled: Bool {
        get {
            migrateHistoryPausedIfNeeded()
            return UserDefaults.standard
                .object(forKey: "ytlite.serverHistory") == nil
                || UserDefaults.standard.bool(forKey: "ytlite.serverHistory")
        }
        set {
            migrateHistoryPausedIfNeeded()
            UserDefaults.standard.set(newValue, forKey: "ytlite.serverHistory")
        }
    }


    // MARK: 再生

    /// デフォルト画質（高さpx、0=自動）
    static var defaultQualityHeight: Int {
        get { UserDefaults.standard.integer(forKey: "ytlite.defaultQuality") }
        set { UserDefaults.standard.set(newValue, forKey: "ytlite.defaultQuality") }
    }

    /// 開始時の画質を下げる（デフォルトON。動画開始から
    /// 2秒間は480p30上限にして再生開始を速くする。
    /// ライブ・Musicには適用しない）
    static var startupQualityCap: Bool {
        get {
            UserDefaults.standard.object(
                forKey: "ytlite.startupQualityCap") == nil
                || UserDefaults.standard.bool(
                    forKey: "ytlite.startupQualityCap")
        }
        set {
            UserDefaults.standard.set(
                newValue, forKey: "ytlite.startupQualityCap")
        }
    }

    /// HDR再生（VP9 HLS、対応動画のみ。デフォルトON、
    /// 公式同様。失敗時は通常のSDR再生へ自動で落とす）
    static var hdrPlayback: Bool {
        get {
            UserDefaults.standard.object(forKey: "ytlite.hdrPlayback") == nil
                || UserDefaults.standard.bool(forKey: "ytlite.hdrPlayback")
        }
        set { UserDefaults.standard.set(newValue, forKey: "ytlite.hdrPlayback") }
    }

    /// デフォルト再生速度
    static var defaultRate: Double {
        get {
            let value = UserDefaults.standard.double(forKey: "ytlite.defaultRate")
            return value > 0 ? value : 1.0
        }
        set { UserDefaults.standard.set(newValue, forKey: "ytlite.defaultRate") }
    }

    /// 動画終了後に次の動画を自動再生（デフォルトON、公式方式）
    static var autoplayNext: Bool {
        get {
            UserDefaults.standard.object(forKey: "ytlite.autoplayNext") == nil
                || UserDefaults.standard.bool(forKey: "ytlite.autoplayNext")
        }
        set { UserDefaults.standard.set(newValue, forKey: "ytlite.autoplayNext") }
    }

    /// バックグラウンド再生（デフォルトON）
    static var backgroundPlayback: Bool {
        get {
            UserDefaults.standard.object(forKey: "ytlite.backgroundPlayback") == nil
                || UserDefaults.standard.bool(forKey: "ytlite.backgroundPlayback")
        }
        set {
            let changed = backgroundPlayback != newValue
            UserDefaults.standard.set(newValue, forKey: "ytlite.backgroundPlayback")
            // PiPコントローラの生成／破棄へ即反映する
            if changed {
                NotificationCenter.default.post(
                    name: .ytPiPSettingChanged, object: nil)
            }
        }
    }

    /// 他アプリと同時再生（デフォルトOFF。ONでは
    /// NowPlaying／リモコン操作が出なくなる）
    static var mixWithOthers: Bool {
        get { UserDefaults.standard.bool(forKey: "ytlite.mixWithOthers") }
        set { UserDefaults.standard.set(newValue, forKey: "ytlite.mixWithOthers") }
    }


    // MARK: 表示

    static let initialMusicTabIsLibraryKey =
        "ytlite.initialMusicTabIsLibrary"

    static var initialMusicTabIsLibrary: Bool {
        UserDefaults.standard.bool(
            forKey: initialMusicTabIsLibraryKey)
    }

    static let musicAmbientBackgroundKey =
        "ytlite.musicAmbientBackground"

    /// スペースモード（デフォルトOFF）。ONでホーム／
    /// 探す／ライブラリ／再生画面の背景が星空＋星雲に
    /// なり、アートワークが惑星表示になる
    static let spaceModeKey = "ytlite.spaceMode"

    static var spaceMode: Bool {
        get { UserDefaults.standard.bool(forKey: spaceModeKey) }
        set { UserDefaults.standard.set(newValue,
                                        forKey: spaceModeKey) }
    }

    /// プレイリストアイコンを再生中の曲に追従させる
    /// （デフォルトOFF）。ONの間は再生元プレイリストの
    /// アイコンが再生中の曲のアートワークにフェードで
    /// 切り替わり、OFFでは元のアイコンのまま
    static let musicPlaylistIconFollowTrackKey =
        "ytlite.musicPlaylistIconFollowTrack"

    /// Musicのクロスフェード（デフォルトOFF）。ONの間は
    /// 次曲を事前に読み込み、曲の終わり数秒で次曲の
    /// 始まりと重ねてフェードする。OFFでは従来通り
    /// 終わってから次曲を読み込む
    static let musicCrossfadeKey = "ytlite.musicCrossfade"

    /// Musicのギャップレス再生（デフォルトOFF）。ONの間は
    /// 次曲を事前に読み込み、曲の終端で重ねずに即切り替える。
    /// クロスフェードもONの場合はクロスフェードを優先する
    static let musicGaplessKey = "ytlite.musicGapless"

    /// Music再生画面のコメントボタン（デフォルトON）。
    /// ONの間は歌詞ボタンの隣にコメントボタンを出し、
    /// 押すとアートワークと差し替えてその曲の
    /// YouTubeコメントを閲覧のみで表示する。
    /// 取得は開いた時だけで、OFFではボタン自体を出さない
    static let musicCommentsKey = "ytlite.musicComments"


    /// Music再生画面のアートワーク画質（長辺px。
    /// 256 / 544 / 720 / 1080、デフォルト720）
    static let musicArtworkQualityKey = "ytlite.musicArtworkQuality"

    /// Musicアートワーク画質（長辺px）。オフライン曲へ
    /// 保存するアートワークもこの画質で取る
    static var musicArtworkQuality: Int {
        get {
            let value = UserDefaults.standard
                .integer(forKey: musicArtworkQualityKey)
            return [256, 544, 720, 1080].contains(value)
                ? value : 720
        }
        set {
            UserDefaults.standard.set(
                [256, 544, 720, 1080].contains(newValue)
                    ? newValue : 720,
                forKey: musicArtworkQualityKey)
        }
    }

    /// Music再生画面のアートワーク枠を画像の縦横比に
    /// 合わせる（デフォルトOFF＝従来通り正方形枠で
    /// 中央切り抜き）。表示だけの切り替えで、取得・
    /// 保存するアートワーク自体は変わらないため
    /// キャッシュは増えない
    static let musicArtworkMatchAspectKey =
        "ytlite.musicArtworkMatchAspect"

    /// Musicアートワークの移動アニメーション（デフォルトON）。
    /// OFFではミニ画像を常時表示し、再生画面はフェードで
    /// 開閉する（移動レイヤーを出さない分軽い）
    static let artworkTransitionKey = "ytlite.artworkTransition"
    static let musicArtworkAnimationKey =
        "ytlite.musicArtworkAnimation"

    /// アプリ全体の表示言語（"ja" / "en"）。未設定時は
    /// 端末の言語（日本語なら日本語、それ以外は英語）。
    /// 設定→表示で変更できる。UI文字列はL10n.swiftの辞書で
    /// 切り替える（サーバー取得テキストは対象外）
    static let appLanguageKey = "ytlite.appLanguage"

    static var defaultAppLanguage: String {
        let preferred = Locale.preferredLanguages.first ?? "ja"
        return preferred.hasPrefix("ja") ? "ja" : "en"
    }

    private static func resolveIsEnglish() -> Bool {
        switch UserDefaults.standard
            .string(forKey: appLanguageKey) {
        case "en": return true
        case "ja": return false
        default: return defaultAppLanguage == "en"
        }
    }

    /// 言語の読み取りキャッシュ。L()はUI文字列ごとに
    /// 呼ばれるため、毎回UserDefaultsを読まない。
    /// 言語の書き込みは@AppStorage（設定画面）経由で
    /// このenumを通らないため、UserDefaultsの変更通知で
    /// 読み直す（通知は書き込み時だけ来るので、読み取り
    /// 回数に対して十分少ない）。通知は書き込みと同期して
    /// 届くため、設定変更直後の再描画にも間に合う
    private static let languageLock = NSLock()
    private static var cachedIsEnglish: Bool?
    private static let languageObserver: NSObjectProtocol = {
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil, queue: nil) { _ in
            let english = Settings.resolveIsEnglish()
            Settings.languageLock.lock()
            Settings.cachedIsEnglish = english
            Settings.languageLock.unlock()
        }
    }()

    static var isEnglish: Bool {
        // 変更通知の登録を先に済ませてから初回読み取りを
        // する（読み取りと登録の間で変更を取りこぼさない）
        _ = languageObserver
        languageLock.lock()
        defer { languageLock.unlock() }
        if let cachedIsEnglish { return cachedIsEnglish }
        let english = resolveIsEnglish()
        cachedIsEnglish = english
        return english
    }

    /// コメント翻訳先の言語コード（Google翻訳のtl値）。
    /// 未設定時は端末の言語（対応外は英語）。
    /// 設定→表示で変更できる
    static let commentTranslationLanguageKey =
        "ytlite.commentTranslationLanguage"

    static var defaultCommentTranslationLanguage: String {
        for preferred in Locale.preferredLanguages {
            if preferred.hasPrefix("zh-Hans")
                || preferred.hasPrefix("zh-CN") {
                return "zh-CN"
            }
            if preferred.hasPrefix("zh") { return "zh-TW" }
            let code = String(preferred.prefix(2))
            if commentTranslationLanguages.contains(code) {
                return code
            }
        }
        return "en"
    }

    /// コメントを画面表示時に事前翻訳するか（デフォルトON）。
    /// 設定→表示→言語「事前に翻訳」
    static let commentPretranslateKey = "ytlite.commentPretranslate"

    /// 選択可能なコメント翻訳言語（未保存・未知の値は日本語）
    static let commentTranslationLanguages = [
        "ja", "en", "ko", "zh-CN", "zh-TW", "es", "fr", "de",
        "pt", "it", "ru", "id", "th", "vi", "hi", "ar",
    ]


    // MARK: Music音質

    /// Music再生の音声ビットレート上限（kbps）。
    /// 0=最高（上限なし、デフォルト）。上限以下で最も高い
    /// 音声形式を選ぶため、曲によっては上限より低い音質になる。
    /// プレイリスト曲キャッシュもこの音質で保存される
    /// （保存済みキャッシュはそのまま再生される）
    static var musicAudioQualityKbps: Int {
        get {
            UserDefaults.standard
                .integer(forKey: "ytlite.musicAudioQualityKbps")
        }
        set {
            UserDefaults.standard.set(max(newValue, 0),
                                      forKey: "ytlite.musicAudioQualityKbps")
        }
    }

    // MARK: Musicキャッシュ（プレイリスト曲のみ）

    static let musicCacheEnabledKey = "ytlite.musicCacheEnabled"
    static let musicCacheLimitMBKey = "ytlite.musicCacheLimitMB"

    /// プレイリスト内の曲を再生時にキャッシュする（デフォルトON）。
    /// OFFにすると保存もキャッシュ再生もしない（保存済みは残る）
    static var musicCacheEnabled: Bool {
        UserDefaults.standard.object(forKey: musicCacheEnabledKey)
            == nil
            || UserDefaults.standard.bool(forKey: musicCacheEnabledKey)
    }

    /// Musicキャッシュの上限（MB、デフォルト512）。
    /// 超えたら最後に再生したのが古い順に消す
    static var musicCacheLimitMB: Int {
        let value = UserDefaults.standard
            .integer(forKey: musicCacheLimitMBKey)
        return value > 0 ? value : 512
    }

    static var musicCacheLimitBytes: Int64 {
        Int64(musicCacheLimitMB) * 1024 * 1024
    }
}

// MARK: - ドメインモデル
//
// InnerTube は表示用テキスト（「123万 回視聴」「3日前」等）を
// ローカライズ済みで返すため、*Text 項目を優先して表示する。
// 数値項目は取れた場合のフォールバック用。

/// 概要欄のリンク区間（チャンネルメンションと
/// X等の外部リンク）。channelIDはUC…のほか
/// @handleの場合があり、外部リンクでは空で
/// externalURLが入る。iconURLは応答に
/// アイコン画像（外部はプラットフォーム、
/// チャンネルはアバター）が含まれる場合のみ。
/// locationは概要欄平文内のUTF-16位置の目安
/// （応答の索引単位が違う場合に備え、表示側で
/// 文字列照合して位置を合わせ直す）
struct DescriptionMention: Hashable, Codable {
    var text: String
    var channelID: String
    var location: Int
    var externalURL: String? = nil
    var iconURL: URL? = nil
}

struct VideoItem: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var channelID: String
    var channelTitle: String
    var thumbnailURL: URL?
    var channelAvatarURL: URL?
    /// コラボ動画のコラボレーター一覧（先頭が主チャンネル）。
    /// 通常動画・旧キャッシュではnil。重なったアイコン表示用
    var collaborators: [ChannelItem]? = nil
    var publishedAt: Date?
    var publishedText: String?
    var viewCount: Int64?
    var viewCountText: String?
    var likeCount: Int64?
    var likeCountText: String?
    var commentCount: Int64?
    var durationSeconds: Int?
    var durationText: String?
    var descriptionText: String
    /// 概要欄のチャンネルメンション。取得経路で
    /// runsが取れない場合はnil（旧キャッシュ互換のため
    /// Optional。nilなら従来通り平文表示）
    var descriptionMentions: [DescriptionMention]? = nil
    var isLive: Bool
    /// ショート形式（reelItemRenderer／shortsLockupViewModel等）
    /// 由来の印。旧キャッシュ互換のためOptional（nil=不明）
    var isShort: Bool? = nil
    /// 履歴の日付セクション見出し
    var historySection: String? = nil
    var isMembersOnly: Bool = false
    /// 配信・プレミア公開予定（まだ再生できない）
    var isUpcoming: Bool = false
    /// 配信・プレミア公開の開始予定時刻（取れた場合）
    var scheduledStartAt: Date? = nil
    /// サーバー側の視聴進捗％（0〜100）。認証取得した一覧
    /// （履歴・登録・ホーム等）の応答にだけ入り、ゲスト取得では
    /// nil。正確な再生位置ではなく％のみ
    var watchedPercent: Int?
    /// 再生リスト内の項目ID（playlistVideoRendererのsetVideoId）。
    /// リストから削除する時に使う
    var playlistSetVideoID: String?

    init(id: String, title: String, channelID: String, channelTitle: String,
         thumbnailURL: URL? = nil, channelAvatarURL: URL? = nil,
         collaborators: [ChannelItem]? = nil,
         publishedAt: Date? = nil, publishedText: String? = nil,
         viewCount: Int64? = nil, viewCountText: String? = nil,
         likeCount: Int64? = nil, likeCountText: String? = nil,
         commentCount: Int64? = nil,
         durationSeconds: Int? = nil, durationText: String? = nil,
         descriptionText: String = "",
         descriptionMentions: [DescriptionMention]? = nil,
         isLive: Bool = false, isShort: Bool? = nil,
         isMembersOnly: Bool = false,
         isUpcoming: Bool = false,
         scheduledStartAt: Date? = nil,
         watchedPercent: Int? = nil,
         playlistSetVideoID: String? = nil) {
        self.id = id
        self.title = title
        self.channelID = channelID
        self.channelTitle = channelTitle
        self.thumbnailURL = thumbnailURL
        self.channelAvatarURL = channelAvatarURL
        self.collaborators = collaborators
        self.publishedAt = publishedAt
        self.publishedText = publishedText
        self.viewCount = viewCount
        self.viewCountText = viewCountText
        self.likeCount = likeCount
        self.likeCountText = likeCountText
        self.commentCount = commentCount
        self.durationSeconds = durationSeconds
        self.durationText = durationText
        self.descriptionText = descriptionText
        self.descriptionMentions = descriptionMentions
        self.isLive = isLive
        self.isShort = isShort
        self.isMembersOnly = isMembersOnly
        self.isUpcoming = isUpcoming
        self.scheduledStartAt = scheduledStartAt
        self.watchedPercent = watchedPercent
        self.playlistSetVideoID = playlistSetVideoID
    }
}

struct ChannelItem: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var descriptionText: String
    var avatarURL: URL? = nil
    var bannerURL: URL? = nil
    var subscriberText: String? = nil
    var videoCountText: String? = nil
    var customURL: String? = nil
}

/// 本文の断片。通常テキストか、カスタム絵文字
/// （emojiURL有り。textは画像未取得時の
/// フォールバック表示用ショートカット表記）。
/// ライブチャットとコメントで共通
struct EmojiTextSegment: Hashable {
    var text: String
    var emojiURL: URL? = nil
    /// カスタム絵文字の断片か（画像URLが無い分も含む）。
    /// 画像なし表示OFF時に、画像URLが引けない分だけ
    /// 落とすための判定用。標準絵文字runはfalse
    var isCustomEmoji: Bool = false
}

struct CommentItem: Identifiable, Hashable {
    var id: String
    var authorName: String
    var authorAvatarURL: URL? = nil
    /// 平文（絵文字はショートカット表記）。
    /// 翻訳・弾幕・判定用
    var text: String
    /// 絵文字画像付き表示用の断片（無ければ空）
    var segments: [EmojiTextSegment] = []
    var likeCount: Int64? = nil
    var likeCountText: String? = nil
    var publishedAt: Date? = nil
    var publishedText: String? = nil
    var replyCount: Int = 0
    var replyCountText: String? = nil
    var replyParams: String? = nil
    /// 返信一覧の継続トークン（commentThreadRendererのrepliesから）
    var repliesToken: String? = nil
    /// 投稿主（動画のチャンネル主）のコメントか。
    /// MWEB commentRendererのauthorIsChannelOwner／
    /// WEB commentEntityPayload author.isCreator
    /// （VM実測2026-12-24、trueの実例あり）
    var isCreator: Bool = false
    /// 固定コメントか。旧形式commentRendererの
    /// pinnedCommentBadge／新形式commentViewModelの
    /// pinnedTextで判定する
    var isPinned: Bool = false
    /// 編集済みコメントか。時刻文字列末尾の
    /// 「（編集済み）」等で判定する
    var isEdited: Bool = false
    /// 投稿者がハートを付けたコメントか。
    /// 旧形式creatorHeartRenderer／新形式
    /// engagementToolbarStateEntityPayloadの
    /// heartStateで判定する
    var isCreatorHearted: Bool = false
    /// ハート表示に添える投稿者アイコンURL
    var creatorHeartAvatarURL: URL? = nil
    /// 時刻順（自作トークン・Android名義）取得時の
    /// 動画内秒。マーカー由来で、本文にタイムスタンプ
    /// 表記が無くても弾幕・並び順に使える。通常取得ではnil
    var timedSeconds: Double? = nil
    /// GIF／画像添付のURL（公式GIFコメント）。
    /// MWEB commentRendererのimageAttachmentViewModel
    /// 配下から取る（実機診断2026-12-28で所在確定）。
    /// 添付なしはnil。本文が空のGIFのみコメントもある
    var attachmentURL: URL? = nil
    /// 添付の縦横比（幅÷高さ）。応答に寸法があれば
    /// 表示枠を先に確保してレイアウト跳びを防ぐ
    var attachmentAspectRatio: Double? = nil
    /// 添付はあるがURLが無い（MWEB応答の
    /// externalImageId＋unsupportedTextのみの
    /// プレースホルダ。実機診断2026-12-28）。
    /// commentsPageがこの印のあるページだけWEBで
    /// 取り直してURLをマージする。表示には使わない
    var hasAttachmentWithoutURL: Bool = false
    /// 自分のコメントの編集用params（応答の
    /// アクションメニューから。無ければnil）
    var editParams: String? = nil
    var editParamsKey: String? = nil
    /// 自分のコメントの削除用action
    var deleteAction: String? = nil
}

extension Array where Element == CommentItem {
    /// 固定コメントを最優先し、次に投稿主コメントを
    /// 先頭へ寄せる。各グループ内とそれ以外は元の順序を保つ
    var pinnedThenCreatorFirst: [CommentItem] {
        filter(\.isPinned)
            + filter { !$0.isPinned && $0.isCreator }
            + filter { !$0.isPinned && !$0.isCreator }
    }
}

struct PlaylistItem: Identifiable, Hashable, Codable {
    var id: String // playlistID
    var title: String
    var videoCountText: String?
    var thumbnailURL: URL?
    var description: String? = nil
    var privacy: String? = nil
}

/// 保存シートの1行。contains は対象動画が入っているか。
/// nil は不明（リンク追加分・フォールバック取得分）
struct SavePlaylistOption: Identifiable, Hashable {
    var playlist: PlaylistItem
    var contains: Bool?
    var id: String { playlist.id }
}

/// リンクから追加したプレイリスト（設定→その他）。
/// 別アカウントの限定公開・共同制作者プレイリストは
/// デバイスコード（TV OAuth）の一覧に返らないため、
/// 共有リンクの list= のIDだけを端末に覚えて、自分の
/// プレイリスト一覧へ統合する。si=（共有トークン）は
/// 保存も送信もしない。限定公開はIDだけで開ける
enum LinkedPlaylists {
    private static let key = "ytlite.linkedPlaylists"
    private static let lock = NSLock()

    static func all() -> [PlaylistItem] {
        lock.lock()
        defer { lock.unlock() }
        return allLocked()
    }

    static var ids: Set<String> { Set(all().map { $0.id }) }

    static func contains(_ id: String) -> Bool {
        all().contains { $0.id == id }
    }

    /// 追加する。同じIDが既にあれば追加せず false
    @discardableResult
    static func add(_ item: PlaylistItem) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var items = allLocked()
        guard !items.contains(where: { $0.id == item.id })
        else { return false }
        items.append(item)
        saveLocked(items)
        return true
    }

    static func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        saveLocked(allLocked().filter { $0.id != id })
    }

    private static func allLocked() -> [PlaylistItem] {
        guard let data = UserDefaults.standard.data(forKey: key)
        else { return [] }
        guard let items = try? JSONDecoder().decode(
            [PlaylistItem].self, from: data) else {
            // 空として上書きされる前に退避しておく
            PersistedDataGuard.backupCorrupt(key: key, data: data)
            return []
        }
        return items
    }

    private static func saveLocked(_ items: [PlaylistItem]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// 共有リンク／ID単体からプレイリストIDだけを抜く。
    /// list= 以外のクエリ（si= 等）は捨てる。URLで
    /// list= が無いもの、動画ID（11文字）・チャンネルID
    /// （UC…）らしいものは受け付けない
    static func playlistID(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var candidate: String?
        if let components = URLComponents(string: trimmed),
           let value = components.queryItems?.first(
            where: { $0.name == "list" })?.value,
           !value.isEmpty {
            candidate = value
        } else if let range = trimmed.range(of: "list=") {
            // URLとして解釈できない貼り付け（前後に文が
            // 付いている等）でも list= の値だけ拾う
            let rest = trimmed[range.upperBound...]
            let value = rest.prefix {
                $0.isLetter || $0.isNumber
                    || $0 == "_" || $0 == "-"
            }
            if !value.isEmpty { candidate = String(value) }
        } else if !trimmed.contains("://"),
                  !trimmed.contains("/"),
                  !trimmed.contains("?"),
                  !trimmed.contains(" "),
                  !trimmed.contains("&") {
            candidate = trimmed
        }
        guard var id = candidate else { return nil }
        if id.hasPrefix("VL"), id.count > 2 {
            id = String(id.dropFirst(2))
        }
        guard id.count >= 13, id.count <= 64,
              !id.hasPrefix("UC"),
              id.allSatisfy({
                  $0.isLetter || $0.isNumber
                      || $0 == "_" || $0 == "-"
              }) else { return nil }
        return id
    }
}

struct AccountInfo: Hashable {
    var name: String
    var handle: String?
    var avatarURL: URL?
}

/// NavigationStack の遷移先（動画ページは PlaybackSession 経由で全面表示）
