# YTLite Music

軽量な iOS 向け YouTube Music クライアント（非公式・無料・非商用）。
SwiftUI 製、サードパーティ依存なし。バージョンは 0.4.\<CI 実行番号\> 形式（ビルド番号も CI 実行番号）。

通常版 [YTLite](https://github.com/386612/yt-lite) の Music 機能だけを切り出した専用版で、
別アプリとして共存できます。2つのリポジトリは別々に編集・ビルドします。

> **非公式アプリです。** YouTube / Google とは無関係で、承認・提携も受けていません。
> データ取得・再生には非公式の InnerTube を使用しているため、YouTube の利用規約への
> 適合は保証されず、仕様変更により予告なく動作しなくなる場合があります。利用は自己責任です。

## 主要機能

- YouTube Music 専用 UI（ホーム／探す／ライブラリ、プレイリスト、いいねした曲）
- 音声のみ再生、同期歌詞（単語同期対応の提供元を含む）、円形波形
- 曲キャッシュによるオフライン再生、オフラインモード
- Music ウィジェット（小・中・大・ロック画面、プレイリスト一覧とシャッフル再生）
- ログイン（デバイスコード）、テーマ・Liquid Glass 切替

## ビルド

GitHub Actions で未署名 IPA をビルドし、固定リリース `ytlite-music-latest` に上書き公開する。
LiveContainer／サイドロードで再署名して使う。

AltStore／SideStore 用ソースURL:

```
https://github.com/386612/yt-lite-music/releases/download/ytlite-music-latest/apps.json
```

Music ウィジェットを使う場合は、SideStore／AltStore のインストール時に
**Keep App Extensions (Register App ID for Each Extension)** を選ぶこと。
Use Main Profile や拡張の削除を選ぶと、App Group が共有されず
ウィジェットに再生中の曲が表示されない（拡張分の App ID を追加で消費する）。

```sh
brew install xcodegen
xcodegen generate
open YTLite.xcodeproj
```

## ライセンス・出典

- 本体のソースコード: **MIT License**（[LICENSE](LICENSE)）
- 第三者データ・コンテンツの出典と条件: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)
  - 同期歌詞は Unison / SimpMusic / lrc.red / BiniLyrics /
    BetterLyrics / LyricsPlus / PaxSenix /
    [LRCLIB](https://lrclib.net/) / Musixmatch / KuGou /
    Megalobiz / YouTube字幕等から取得し、取得できた提供元名を
    アプリ内に表示します。歌詞の著作権は各権利者に帰属します。
  - 音楽・サムネイル等のコンテンツ、および YouTube / YouTube Music の
    名称・ロゴの権利は各権利者（Google LLC 等）に帰属します。
    本リポジトリにコンテンツは同梱していません。
