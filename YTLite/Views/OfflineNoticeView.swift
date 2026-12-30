import SwiftUI

/// オフライン表示（wifi.slash＋見出し＋説明＋任意の
/// 再試行）。ホーム・検索・動画詳細・Musicで共通。
/// 色だけ画面テーマに合わせて渡す
struct OfflineNoticeView: View {
    /// trueならオフラインモード、falseなら圏外の文言
    let offlineMode: Bool
    var primary: Color = YTColor.primaryText
    var secondary: Color = YTColor.secondaryText
    var spacing: CGFloat = 12
    var retryForeground: Color = YTColor.background
    var retryBackground: Color = YTColor.primaryText
    var onRetry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: spacing) {
            Image(systemName: "wifi.slash")
                .font(.largeTitle)
                .foregroundColor(primary)
            Text(verbatim: L(offlineMode
                ? "オフラインモードです" : "オフラインです"))
                .font(.subheadline.bold())
                .foregroundColor(primary)
            Text(verbatim: L(offlineMode
                ? "オフラインモードのため表示できません"
                : "インターネット接続を確認してください"))
                .font(.footnote)
                .foregroundColor(secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if let onRetry {
                Button(L("再試行")) { onRetry() }
                    .font(.subheadline.bold())
                    .foregroundColor(retryForeground)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(retryBackground)
                    .cornerRadius(20)
            }
        }
    }
}
