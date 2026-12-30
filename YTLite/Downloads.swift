import Foundation

/// ファイル名の安全性判定と、記録から参照されていない
/// ファイルの掃除（Musicキャッシュで使う）
enum DownloadManager {
    /// fileNameは単一コンポーネントだけを許可する。
    /// "../"等を含む記録で保存先ディレクトリの外を
    /// 読み書き・削除しないため
    nonisolated static func isSafeFileName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".."
            && !name.contains("/")
    }
}

/// 記録から参照されていないファイルの掃除（共通）
enum OrphanFileCleanup {
    static func run(directory: URL, referenced: Set<String>) {
        guard let names = try? FileManager.default
            .contentsOfDirectory(atPath: directory.path)
        else { return }
        for name in names where !referenced.contains(name) {
            let url = directory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: url)
        }
    }
}
