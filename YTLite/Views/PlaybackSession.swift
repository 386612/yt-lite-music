import SwiftUI
import Combine
import Foundation

/// 購読なしでセッション参照だけ渡すためのキー。
/// タップで開くだけの画面がEnvironmentObjectで購読すると、
/// セッションのあらゆる変化で一覧全体が再評価される
private struct PlaybackSessionRefKey: EnvironmentKey {
    static let defaultValue: PlaybackSession? = nil
}
extension EnvironmentValues {
    var playbackSessionRef: PlaybackSession? {
        get { self[PlaybackSessionRefKey.self] }
        set { self[PlaybackSessionRefKey.self] = newValue }
    }
}

/// 再生セッション。Musicの曲の再生状態とNow Playing／
/// リモート操作、ウィジェット操作の受け口を持つ。
/// キューはMusicView側が持ち、次曲／前曲は
/// ハンドラ経由でMusicViewへ渡す
@MainActor
final class PlaybackSession: NSObject, ObservableObject {
    let player = PlayerController()
    /// 現在再生中の曲
    @Published var currentVideo: VideoItem?
    /// 現在の再生がMusicの曲か（音声のみ再生）
    @Published var isMusicTrack = false
    /// ウィジェットタップでMusic再生画面を開く信号
    /// （MusicViewが受けて展開する）
    @Published private(set) var musicNowPlayingRequestCounter = 0
    func requestMusicNowPlaying() {
        musicNowPlayingRequestCounter += 1
    }
    /// Now Playingのアートワーク用サムネイル
    var currentThumbnailURL: URL? {
        currentVideo?.thumbnailURL
    }
    /// Musicの次曲／前曲（キューはMusicView側が持つため、
    /// リモート操作の実行先をMusicViewが登録する）
    var musicNextHandler: (() -> Void)?
    var musicPreviousHandler: (() -> Void)?
    private var nowPlayingCancellables: Set<AnyCancellable> = []

    override init() {
        super.init()
        setupNowPlaying()
    }

    // MARK: - Now Playing（ダイナミックアイランド等）／リモート操作

    private func setupNowPlaying() {
        // Musicウィジェットのボタン（AudioPlaybackIntentとして
        // 本体プロセスで実行される）の実行先。Musicの曲が
        // 無い時は操作しない（通常動画再生中にウィジェットの
        // 次曲でMusicキューを進めないため）
        MusicWidgetActionHandler.handler = { [weak self] action in
            guard let self else { return }
            // プレイリスト再生は曲が無い状態から始める操作
            // なので、Music再生中ガードの外で処理する。
            // 実行はショートカットと同じ経路（MusicView消費）
            if case .playPlaylist(let id, let shuffle) = action {
                MusicShortcutCenter.shared.enqueue(
                    .playPlaylist(id: id, shuffle: shuffle,
                                  opensMusic: false))
                return
            }
            guard self.isMusicTrack,
                  self.currentVideo != nil else { return }
            switch action {
            case .togglePlayPause:
                self.player.togglePlayPause()
                self.refreshNowPlaying(force: true)
            case .nextTrack:
                if let handler = self.musicNextHandler {
                    handler()
                } else {
                    // MusicView未生成時はコマンドとして預け、
                    // 生成時に消費させる
                    MusicShortcutCenter.shared
                        .enqueue(.nextTrack)
                }
            case .previousTrack:
                if let handler = self.musicPreviousHandler {
                    handler()
                } else {
                    MusicShortcutCenter.shared
                        .enqueue(.previousTrack)
                }
            case .playPlaylist:
                break // 上で処理済み
            }
        }
        let center = NowPlayingCenter.shared
        center.configureIfNeeded()
        center.onPlay = { [weak self] in
            guard let self, self.currentVideo != nil else { return }
            self.player.play()
            self.refreshNowPlaying(force: true)
        }
        center.onPause = { [weak self] in
            guard let self, self.currentVideo != nil else { return }
            self.player.pause()
            self.refreshNowPlaying(force: true)
        }
        center.onTogglePlayPause = { [weak self] in
            guard let self, self.currentVideo != nil else { return }
            self.player.togglePlayPause()
            self.refreshNowPlaying(force: true)
        }
        center.onNext = { [weak self] in
            guard let self, self.currentVideo != nil else { return }
            self.musicNextHandler?()
        }
        center.onPrevious = { [weak self] in
            guard let self, self.currentVideo != nil else { return }
            self.musicPreviousHandler?()
        }
        center.onSeek = { [weak self] position in
            guard let self, self.currentVideo != nil else { return }
            let duration = self.player.duration
            let target = duration > 0
                ? min(max(position, 0), duration)
                : max(position, 0)
            self.player.seek(to: target)
            self.refreshNowPlaying(force: true)
        }
        center.onSkip = { [weak self] delta in
            guard let self, self.currentVideo != nil else { return }
            self.player.seekBy(delta)
            self.refreshNowPlaying(force: true)
        }
        // 状態変化で表示を更新する。@Publishedは値が入る前に
        // 通知されるため、receive(on:)で次のメインループまで
        // 遅らせて確定後の値を読む。位置監視（0.25秒ごと）も
        // 流すが、書き直しはNowPlayingCenter側で署名と
        // 補間ずれを見て間引く
        let triggers: [AnyPublisher<Void, Never>] = [
            $currentVideo.map { _ in () }.eraseToAnyPublisher(),
            $isMusicTrack.map { _ in () }.eraseToAnyPublisher(),
            player.$isPlaying.map { _ in () }.eraseToAnyPublisher(),
            player.$duration.map { _ in () }.eraseToAnyPublisher(),
            player.$effectiveRate.map { _ in () }
                .eraseToAnyPublisher(),
            player.$ended.map { _ in () }.eraseToAnyPublisher(),
            player.$currentVideoID.map { _ in () }
                .eraseToAnyPublisher(),
            player.clock.$currentTime.map { _ in () }
                .eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(triggers)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshNowPlaying()
            }
            .store(in: &nowPlayingCancellables)
    }

    /// 現在の再生内容をNow Playingへ反映する。
    /// 再生対象が無い（閉じた・停止した）時は表示を消す
    func refreshNowPlaying(force: Bool = false) {
        guard let video = currentVideo,
              player.currentVideoID == video.id else {
            NowPlayingCenter.shared.clear()
            return
        }
        let duration = player.duration > 0
            ? player.duration
            : Double(video.durationSeconds ?? 0)
        let elapsed = duration > 0
            ? min(max(player.currentTime, 0), duration)
            : max(player.currentTime, 0)
        NowPlayingCenter.shared.update(
            videoID: video.id,
            title: video.title,
            artist: video.channelTitle,
            isMusic: isMusicTrack,
            isLive: video.isLive,
            isPlaying: player.isPlaying && !player.ended,
            rate: Double(player.effectiveRate),
            duration: duration,
            elapsed: elapsed,
            artworkURL: currentThumbnailURL,
            canNext: musicNextHandler != nil,
            canPrevious: true,
            canSeek: !video.isLive && duration > 0,
            force: force)
    }
}
