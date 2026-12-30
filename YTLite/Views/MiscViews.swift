import SwiftUI
import UIKit
import AVFoundation
import WidgetKit
import WebKit

/// 設定の説明文。常時出さずⓘからシートで出す
private struct SettingsInfo: Identifiable {
    var title: String
    var message: String
    var id: String { title + message }
}

private struct PulsingDot: View {
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle().fill(Color.green.opacity(0.5))
                    .frame(width: 8, height: 8)
                    .scaleEffect(pulsing ? 2.2 : 1)
                    .opacity(pulsing ? 0 : 0.7)
            }
            Circle().fill(Color.green)
                .frame(width: 8, height: 8)
        }
        .frame(width: 12, height: 12)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4)
                .repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
        .onDisappear {
            // 無限アニメーションを画面外に残さない
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { pulsing = false }
        }
    }
}

struct SettingsInfoButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "info.circle")
                .font(.footnote)
                .foregroundColor(YTColor.secondaryText.opacity(0.55))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("詳細"))
    }
}

/// 歌詞提供元の説明シート。設定とプレーヤーの
/// 提供元シートで共通
struct LyricsProviderInfoSheet: View {
    var provider: LyricsProvider
    var onClose: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(provider.displayName)
                    .font(.headline)
                    .foregroundColor(YTColor.primaryText)
                Spacer()
                Button(L("閉じる")) { onClose() }
                    .font(.subheadline.weight(.semibold))
            }
            Text(provider.detail)
                .font(.caption)
                .foregroundColor(.gray)
            Text(verbatim: provider.infoText)
                .font(.subheadline)
                .foregroundColor(YTColor.secondaryText)
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.medium])
        .ytSheetBackground()
    }
}

/// 実験設定の1行。スライダーと数値入力のどちらでも
/// 変えられ、数値は範囲内へ収めて保存する
private struct OfficialTabBarValueRow: View {
    var title: String
    @Binding var value: Double
    var defaultValue: Double
    var range: ClosedRange<Double>
    var step: Double
    @State private var text = ""
    @State private var draft: Double?
    @FocusState private var focused: Bool

    /// スライド中は下書きだけ動かし、止めた時に保存・反映する
    /// （連続したUserDefaults書き込みと再描画を避ける）
    private var clampedValue: Binding<Double> {
        Binding(
            get: {
                min(max(draft ?? value, range.lowerBound),
                    range.upperBound)
            },
            set: { draft = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                    Text(verbatim: String(
                        format: L("初期値 %@"),
                        formatted(defaultValue)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("0.00", text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 76)
                    .focused($focused)
                    .accessibilityLabel(title)
                    .onSubmit { commit() }
            }
            Slider(value: clampedValue, in: range, step: step) {
                editing in
                if !editing, let draft {
                    value = draft
                    self.draft = nil
                }
            }
        }
        .onAppear { text = formatted(value) }
        .onChange(of: value) { _, newValue in
            text = formatted(newValue)
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { commit() }
        }
    }

    private func formatted(_ number: Double) -> String {
        String(format: "%.2f", number)
    }

    private func commit() {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        if let number = Double(normalized) {
            value = min(max(number, range.lowerBound),
                        range.upperBound)
        }
        text = formatted(value)
    }
}


/// 背景アートワークへ重ねる黒幕の濃さ（0〜0.8）。
/// スライド中は下書きだけ動かし、離した時に保存・反映する
/// （連続した保存とウィジェット再読込を避ける）
private struct WidgetBackgroundDimRow: View {
    @Binding var config: MusicWidgetConfig
    let sizeKey: String
    @State private var draft: Double?

    private var value: Binding<Double> {
        Binding(
            get: {
                draft ?? config.backgroundDimOpacity(
                    sizeKey: sizeKey)
            },
            set: { draft = $0 })
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: L("黒幕"))
            Slider(value: value, in: 0...0.8, step: 0.01) {
                editing in
                if !editing, let draft {
                    config.setBackgroundDimOpacity(
                        draft, sizeKey: sizeKey)
                    self.draft = nil
                }
            }
            Text(verbatim:
                "\(Int((value.wrappedValue * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .disabled(!config.blurredBackground(
            sizeKey: sizeKey))
        .opacity(config.blurredBackground(
            sizeKey: sizeKey) ? 1 : 0.4)
    }
}


/// ウィジェット部品の配置編集。5列×9行の区切り枠へ
/// 部品をドラッグして移す（完全自由配置ではなく
/// 枠へ吸着する離散配置）。サイズごとに別配置で、
/// 移動先に部品が居たら入れ替わる。
/// プレビューはチップではなく実物と同じ部品・寸法・
/// 背景で描き、再生中の曲があればその曲名と
/// アートワークを使う
private struct WidgetLayoutEditor: View {
    @Binding var config: MusicWidgetConfig
    @Binding var sizeKey: String
    @State private var dragging: MusicWidgetPart?
    @State private var selected: MusicWidgetPart = .artwork
    @State private var dragTranslation = CGSize.zero
    @State private var previewState = MusicWidgetStore.load()
    @State private var previewArtwork: UIImage?
    @State private var repeatTask: Task<Void, Never>?

    private var aspect: CGFloat {
        switch sizeKey {
        case "small": return 1
        case "large": return 338.0 / 354.0
        default: return 338.0 / 158.0
        }
    }

    // 小は実物比（中・大の約47%幅）で中央に置く。
    // 全幅に広げると大とほぼ同じ大きさに見えるため
    private var widthFraction: CGFloat {
        sizeKey == "small" ? 158.0 / 338.0 : 1
    }

    // 部品寸法はウィジェット本体（YTLiteWidget）と
    // 同じ値。プレビュー幅も実物に近いため、
    // そのままのpt数で実物通りに見える
    private var artworkSize: CGFloat {
        switch sizeKey {
        case "small": return 40
        case "large": return 168
        default: return 104
        }
    }

    private var artworkCorner: CGFloat {
        switch sizeKey {
        case "small": return 8
        case "large": return 16
        default: return 12
        }
    }

    private var titleSize: CGFloat {
        switch sizeKey {
        case "small": return 14
        case "large": return 19
        default: return 16
        }
    }

    private var artistSize: CGFloat {
        switch sizeKey {
        case "small": return 12
        case "large": return 15
        default: return 13
        }
    }

    private var controlSize: CGFloat {
        switch sizeKey {
        case "small": return 24
        case "large": return 34
        default: return 28
        }
    }

    private func isVisible(_ part: MusicWidgetPart) -> Bool {
        config.isVisible(part: part, sizeKey: sizeKey)
    }

    private func cellCenter(_ cell: Int,
                            size: CGSize) -> CGPoint {
        let column = cell % MusicWidgetConfig.gridColumns
        let row = cell / MusicWidgetConfig.gridColumns
        return CGPoint(
            x: size.width * (CGFloat(column) + 0.5)
                / CGFloat(MusicWidgetConfig.gridColumns),
            y: size.height * (CGFloat(row) + 0.5)
                / CGFloat(MusicWidgetConfig.gridRows))
    }

    private var actualSize: CGSize {
        switch sizeKey {
        case "small": return CGSize(width: 158, height: 158)
        case "large": return CGSize(width: 338, height: 354)
        default: return CGSize(width: 338, height: 158)
        }
    }
    private func margin(_ size: CGSize) -> CGFloat {
        16 * size.width / actualSize.width
    }
    private func innerSize(_ size: CGSize) -> CGSize {
        CGSize(width: size.width - margin(size) * 2,
               height: size.height - margin(size) * 2)
    }
    private func scale(_ size: CGSize) -> CGFloat {
        size.width / (actualSize.width - 32)
    }

    private func textWidth(width: CGFloat) -> CGFloat {
        switch sizeKey {
        case "small": return width
        case "large": return min(width * 0.78, 240)
        default: return width * 0.58
        }
    }

    /// 進捗バーの幅。ウィジェット本体と同じく、
    /// 中は右列（曲名と同じ幅）に収める
    private func progressWidth(width: CGFloat) -> CGFloat {
        let k = width / (actualSize.width - 32)
        return sizeKey == "medium"
            ? textWidth(width: width)
            : max(0, width - 16 * k)
    }

    /// 部品の概算サイズ。ウィジェット本体と同じ計算で、
    /// 枠中心への配置ではみ出しを抑えるために使う
    private func partSize(_ part: MusicWidgetPart,
                          size: CGSize) -> CGSize {
        let k = scale(size)
        switch part {
        case .artwork:
            return CGSize(width: artworkSize * k,
                          height: artworkSize * k)
        case .title:
            return CGSize(
                width: textWidth(width: size.width),
                height: titleSize * 2.6 * k)
        case .artist:
            return CGSize(
                width: textWidth(width: size.width),
                height: artistSize * 1.5 * k)
        case .previous, .playPause, .next:
            return CGSize(width: controlSize * k,
                          height: controlSize * k)
        case .progress:
            return CGSize(
                width: progressWidth(width: size.width),
                height: (sizeKey == "small" ? 12 : 24) * k)
        }
    }

    /// 実物と同じ、はみ出さない範囲へ寄せた表示位置
    private func anchor(part: MusicWidgetPart,
                        size: CGSize) -> CGPoint {
        let center = cellCenter(
            config.placement(part: part, sizeKey: sizeKey),
            size: size)
        let partSize = partSize(part, size: size)
        var x = center.x
        var y = center.y
        if partSize.width < size.width {
            x = min(max(x, partSize.width / 2),
                    size.width - partSize.width / 2)
        } else {
            x = size.width / 2
        }
        if partSize.height < size.height {
            y = min(max(y, partSize.height / 2),
                    size.height - partSize.height / 2)
        } else {
            y = size.height / 2
        }
        let off = config.offset(part: part, sizeKey: sizeKey)
        let k = scale(size)
        return CGPoint(x: x + off.x * k, y: y + off.y * k)
    }

    var body: some View {
        Group {
            // 公式チップと同じ、選択中だけ反転する
            // セグメント。.borderedだと各ボタンに
            // 青い枠が付き、入れ物と二重になって見える
            HStack(spacing: 2) {
                ForEach([("small", L("小")),
                         ("medium", L("中")),
                         ("large", L("大"))],
                        id: \.0) { key, label in
                    let isSelected = sizeKey == key
                    Button {
                        withAnimation(
                            .easeInOut(duration: 0.18)) {
                            sizeKey = key
                        }
                    } label: {
                        Text(verbatim: label)
                            .font(.subheadline.weight(
                                isSelected
                                    ? .semibold : .medium))
                            .foregroundStyle(isSelected
                                ? YTColor.background
                                : YTColor.secondaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(
                                isSelected
                                    ? YTColor.primaryText
                                    : Color.clear,
                                in: RoundedRectangle(
                                    cornerRadius: 8,
                                    style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(
                        isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(
                YTColor.background,
                in: RoundedRectangle(
                    cornerRadius: 11, style: .continuous))
            GeometryReader { outer in
              GeometryReader { geo in
                ZStack {
                    previewBackground(size: geo.size)
                    ForEach(MusicWidgetPart.allCases
                                .filter { isVisible($0) },
                            id: \.rawValue) { part in
                        previewPart(part, size: geo.size)
                    }
                }
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(
                    cornerRadius: 16, style: .continuous))
              }
              .frame(width: outer.size.width * widthFraction,
                     height: outer.size.height)
              .frame(maxWidth: .infinity,
                     maxHeight: .infinity)
            }
            .aspectRatio(aspect / widthFraction,
                         contentMode: .fit)
            HStack(spacing: 8) {
                Text(verbatim: L(
                    "部品をドラッグして移動"))
                    .font(.caption)
                    .foregroundStyle(YTColor.secondaryText)
                Spacer()
                Button {
                    var updated = config
                    for part in MusicWidgetPart.allCases {
                        updated.placements.removeValue(
                            forKey: "\(sizeKey).\(part.rawValue)")
                    }
                    // 旧形式の一括配置も消さないと
                    // 既定配置へ戻らない
                    updated.placements.removeValue(
                        forKey: "\(sizeKey).controls")
                    for part in MusicWidgetPart.allCases {
                        updated.offsets.removeValue(
                            forKey: "\(sizeKey).\(part.rawValue)")
                    }
                    config = updated
                } label: {
                    Label(L("配置を戻す"),
                          systemImage:
                            "arrow.counterclockwise")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YTColor.primaryText)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            YTColor.background,
                            in: Capsule())
                }
                .buttonStyle(.plain)
            }
            offsetControls
        }
        .padding(.vertical, 4)
        .task {
            // 再生中のアートワークがあれば実物で出す
            previewState = MusicWidgetStore.load()
            guard let name = previewState?.artworkFileName,
                  let container =
                    MusicWidgetStore.containerURL,
                  let data = try? Data(
                    contentsOf: container
                        .appendingPathComponent(name))
            else { return }
            previewArtwork = UIImage(data: data)
        }
    }

    /// 選択中部品の微調整。行の面より一段沈めた
    /// カードにまとめ、矢印は十字キー、中央は
    /// リセット、右に x / y の入力欄を積む
    private var offsetControls: some View {
        // 表示は既定配置からのずれ。既定のずれ自体は
        // 見せない（0が既定の位置）
        let base = config.baseOffset(
            part: selected, sizeKey: sizeKey)
        let absolute = config.offset(
            part: selected, sizeKey: sizeKey)
        let offset = (x: absolute.x - base.x,
                      y: absolute.y - base.y)
        let isReset = config.offsets[
            "\(sizeKey).\(selected.rawValue)"] == nil
        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text(verbatim: partName(selected))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YTColor.primaryText)
                Spacer()
                Text(verbatim:
                    "x \(Int(offset.x.rounded()))"
                    + " · y \(Int(offset.y.rounded()))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(YTColor.secondaryText)
            }
            HStack(spacing: 12) {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Color.clear
                            .frame(width: 38, height: 38)
                        arrowButton("chevron.up") {
                            adjust(dx: 0, dy: -1)
                        }
                        Color.clear
                            .frame(width: 38, height: 38)
                    }
                    HStack(spacing: 4) {
                        arrowButton("chevron.left") {
                            adjust(dx: -1, dy: 0)
                        }
                        Button {
                            var updated = config
                            updated.offsets.removeValue(
                                forKey: "\(sizeKey).\(selected.rawValue)")
                            config = updated
                        } label: {
                            Image(systemName:
                                "arrow.counterclockwise")
                                .font(.system(
                                    size: 13,
                                    weight: .semibold))
                                .foregroundStyle(
                                    YTColor.primaryText)
                                .frame(
                                    width: 38, height: 38)
                                .background(
                                    YTColor.surface,
                                    in: RoundedRectangle(
                                        cornerRadius: 10,
                                        style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isReset)
                        .opacity(isReset ? 0.35 : 1)
                        .accessibilityLabel(L("戻す"))
                        arrowButton("chevron.right") {
                            adjust(dx: 1, dy: 0)
                        }
                    }
                    HStack(spacing: 4) {
                        Color.clear
                            .frame(width: 38, height: 38)
                        arrowButton("chevron.down") {
                            adjust(dx: 0, dy: 1)
                        }
                        Color.clear
                            .frame(width: 38, height: 38)
                    }
                }
                VStack(spacing: 8) {
                    offsetField("x", isX: true)
                    offsetField("y", isX: false)
                }
            }
        }
        .padding(12)
        .background(
            YTColor.background,
            in: RoundedRectangle(
                cornerRadius: 14, style: .continuous))
    }

    private func offsetField(
        _ label: String, isX: Bool
    ) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(YTColor.secondaryText)
            TextField("0", value: offsetBinding(isX: isX),
                      format: .number)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(YTColor.primaryText)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        // 十字キー（38×3＋間隔4×2）の高さに
        // 2欄で合わせる
        .frame(height: 57)
        .background(
            YTColor.surface,
            in: RoundedRectangle(
                cornerRadius: 10, style: .continuous))
    }

    private func partName(_ part: MusicWidgetPart) -> String {
        switch part {
        case .artwork: return L("アートワーク")
        case .title: return L("曲名")
        case .artist: return L("アーティスト")
        case .previous: return L("前の曲")
        case .playPause: return L("再生")
        case .next: return L("次の曲")
        case .progress: return L("進捗バー")
        }
    }

    private func offsetBinding(isX: Bool) -> Binding<Double> {
        Binding(
            get: {
                // 既定配置からのずれとして見せる
                let base = config.baseOffset(
                    part: selected, sizeKey: sizeKey)
                let off = config.offset(
                    part: selected, sizeKey: sizeKey)
                return isX ? off.x - base.x : off.y - base.y
            },
            set: { value in
                var updated = config
                let base = updated.baseOffset(
                    part: selected, sizeKey: sizeKey)
                let off = updated.offset(
                    part: selected, sizeKey: sizeKey)
                updated.offsets[
                    "\(sizeKey).\(selected.rawValue)"] =
                    isX ? [value + base.x, off.y]
                        : [off.x, value + base.y]
                config = updated
            })
    }

    private func adjust(dx: Double, dy: Double) {
        var updated = config
        let off = updated.offset(part: selected, sizeKey: sizeKey)
        // 既に保存されている小数のずれも、
        // 十字キーを押した時点で整数に寄せる
        updated.offsets["\(sizeKey).\(selected.rawValue)"] =
            [(off.x + dx).rounded(),
             (off.y + dy).rounded()]
        config = updated
    }

    private func arrowButton(
        _ icon: String, action: @escaping () -> Void
    ) -> some View {
        // 十字キーの1マス。長押しリピートは
        // 下のドラッグ監視だけで行う（長押し
        // ジェスチャと重ねると二重に進む）
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(YTColor.primaryText)
                .frame(width: 38, height: 38)
                .background(
                    YTColor.surface,
                    in: RoundedRectangle(
                        cornerRadius: 10,
                        style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard repeatTask == nil else { return }
                    repeatTask = Task { @MainActor in
                        try? await Task.sleep(
                            nanoseconds: 400_000_000)
                        while !Task.isCancelled {
                            action()
                            try? await Task.sleep(
                                nanoseconds: 100_000_000)
                        }
                    }
                }
                .onEnded { _ in
                    repeatTask?.cancel()
                    repeatTask = nil
                })
    }

    @ViewBuilder
    private func previewBackground(
        size: CGSize) -> some View {
        if config.blurredBackground(sizeKey: sizeKey),
           let previewArtwork {
            Image(uiImage: previewArtwork)
                .resizable()
                .scaledToFill()
                .frame(width: size.width,
                       height: size.height)
                .overlay(Color.black.opacity(
                    config.backgroundDimOpacity(
                        sizeKey: sizeKey)))
                .clipped()
        } else {
            LinearGradient(
                colors: [Color(red: 0.98, green: 0.18,
                               blue: 0.34),
                         Color(red: 0.49, green: 0.23,
                               blue: 1.0)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing)
        }
    }

    private var previewProgress: some View {
        let duration = previewState?.duration ?? 0
        let total = duration > 0 ? duration : 240
        let elapsed = previewState?.hasTrack == true
            ? min(previewState?.estimatedElapsed(
                at: Date()) ?? 60, total)
            : 60
        return VStack(spacing: 2) {
            ProgressView(value: elapsed, total: total)
                .progressViewStyle(.linear)
                .tint(.white)
            // 小は実物と同じくバーだけ
            if sizeKey != "small" {
                HStack {
                    Text(verbatim: timeText(elapsed))
                    Spacer()
                    Text(verbatim: timeText(total))
                }
                .font(.system(size: 11))
                .opacity(0.75)
            }
        }
    }

    private func timeText(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return "\(total / 60):"
            + String(format: "%02d", total % 60)
    }

    /// 実物と同じ部品を、ドラッグできる形で出す。
    /// 非表示の部品は薄く＋破線枠で、配置だけ
    /// 先に変えられるようにする
    private func previewPart(_ part: MusicWidgetPart,
                             size: CGSize) -> some View {
        let center = anchor(part: part, size: innerSize(size))
        let isDragging = dragging == part
        let visible = isVisible(part)
        return partContent(part, size: innerSize(size))
            .opacity(visible ? 1 : 0.35)
            .overlay {
                if selected == part {
                    RoundedRectangle(
                        cornerRadius: 8, style: .continuous)
                        .stroke(Color.yellow, lineWidth: 2)
                } else if !visible || isDragging {
                    RoundedRectangle(
                        cornerRadius: 8, style: .continuous)
                        .stroke(
                            isDragging
                                ? Color.blue
                                : Color.white.opacity(0.7),
                            style: StrokeStyle(
                                lineWidth: 1.5,
                                dash: isDragging
                                    ? [] : [4, 3]))
                }
            }
            .scaleEffect(isDragging ? 1.05 : 1)
            .shadow(color: .black.opacity(
                        isDragging ? 0.4 : 0),
                    radius: 6)
            .contentShape(Rectangle())
            .onTapGesture { selected = part }
            .position(
                x: center.x + margin(size) + (isDragging
                    ? dragTranslation.width : 0),
                y: center.y + margin(size) + (isDragging
                    ? dragTranslation.height : 0))
            .zIndex(isDragging ? 1 : 0)
            // Formのスクロールよりドラッグを優先する
            .highPriorityGesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        dragging = part
                        dragTranslation = value.translation
                    }
                    .onEnded { value in
                        selected = part
                        var updated = config
                        let off = updated.offset(
                            part: part, sizeKey: sizeKey)
                        // ドラッグ量は連続値なので、そのまま
                        // 足すと小数だらけになる。十字キーと
                        // 同じ1pt刻みに丸めて保存する
                        updated.offsets[
                            "\(sizeKey).\(part.rawValue)"] = [
                            (off.x + value.translation.width
                                / (size.width / actualSize.width))
                                .rounded(),
                            (off.y + value.translation.height
                                / (size.width / actualSize.width))
                                .rounded()]
                        config = updated
                        dragging = nil
                        dragTranslation = .zero
                    })
    }

    @ViewBuilder
    private func partContent(_ part: MusicWidgetPart,
                             size: CGSize) -> some View {
        let width = size.width
        let k = scale(size)
        switch part {
        case .artwork:
            if let previewArtwork {
                Image(uiImage: previewArtwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: artworkSize * k,
                           height: artworkSize * k)
                    .clipShape(RoundedRectangle(
                        cornerRadius: artworkCorner * k,
                        style: .continuous))
            } else {
                RoundedRectangle(
                    cornerRadius: artworkCorner * k,
                    style: .continuous)
                    .fill(Color.white.opacity(0.22))
                    .frame(width: artworkSize * k,
                           height: artworkSize * k)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(
                                size: artworkSize * 0.4 * k))
                    }
            }
        case .title:
            Text(verbatim: previewState?.hasTrack == true
                 ? previewState?.title ?? ""
                 : L("曲名"))
                .font(.system(size: titleSize * k,
                              weight: .bold))
                .lineLimit(2)
                .frame(width: textWidth(width: width),
                       alignment: .leading)
        case .artist:
            Text(verbatim: previewState?.hasTrack == true
                 ? previewState?.artist ?? ""
                 : L("アーティスト"))
                .font(.system(size: artistSize * k))
                .opacity(0.75)
                .lineLimit(1)
                .frame(width: textWidth(width: width),
                       alignment: .leading)
        case .previous:
            controlIcon("backward.fill",
                        size: controlSize * 0.8 * k)
        case .playPause:
            controlIcon(
                previewState?.isPlaying == true
                    ? "pause.fill" : "play.fill",
                size: controlSize * k)
        case .next:
            controlIcon("forward.fill",
                        size: controlSize * 0.8 * k)
        case .progress:
            previewProgress
                .frame(width: progressWidth(width: width),
                       height: (sizeKey == "small"
                           ? 12 : 24) * k)
        }
    }

    private func controlIcon(_ name: String,
                             size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size))
            // 見た目は実物通り、掴める範囲だけ広げる
            .frame(width: max(size, 36),
                   height: max(size, 36))
    }
}

// MARK: - 設定シート（カテゴリ分け、公式設定画面寄せのコンパクトな行）

struct SettingsSheetView: View {
    var onChange: () -> Void

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var offlineMode = Settings.offlineModeEnabled
    @State private var widgetConfig1 =
        MusicWidgetStore.loadConfig(slot: 1)
    @State private var widgetConfig2 =
        MusicWidgetStore.loadConfig(slot: 2)
    // 表示チェック・背景・配置はサイズ別。編集中の
    // サイズをチェック欄とプレビューで共有する
    @State private var widgetSizeKey1 = "medium"
    @State private var widgetSizeKey2 = "medium"
    @State private var oauthLoggedIn = OAuth.isLoggedIn
    @State private var cookieLoggedIn = CookieAuth.isLoggedIn
    @State private var showCookieLogin = false
    @State private var accountInfo: AccountInfo?
    @State private var deviceCode: OAuth.DeviceCode?
    @State private var loginError: String?
    @State private var loginTask: Task<Void, Never>?

    // 再生
    @State private var musicAudioQuality = Settings.musicAudioQualityKbps
    @State private var defaultRate = Settings.defaultRate
    @State private var autoplayNext = Settings.autoplayNext
    @State private var backgroundPlayback = Settings.backgroundPlayback
    @State private var mixWithOthers = Settings.mixWithOthers
    @AppStorage(Settings.imagelessEmojiKey)
    private var imagelessEmojiOn = true
    // 表示
    @AppStorage(Settings.themeModeKey) private var themeMode = "dark"
    @AppStorage(Settings.liquidGlassKey) private var liquidGlass = true
    @AppStorage(Settings.skipDurationKey) private var skipDuration = 0.45
    @AppStorage(Settings.skipDelayKey) private var skipDelay = 0.65
    @AppStorage(Settings.skipSpacingKey) private var skipSpacing = 9.0
    @AppStorage(Settings.skipMoveDelayKey) private var skipMoveDelay = 0.0
    @AppStorage(Settings.skipMoveSpeedKey) private var skipMoveSpeed = 1.0
    @AppStorage(Settings.skipInnerFadeDurationKey) private var skipInnerFadeDuration = 0.35
    @AppStorage(Settings.skipEdgeFadeStartKey) private var skipEdgeFadeStart = 0.0
    @AppStorage(Settings.skipEdgeFadeDurationKey) private var skipEdgeFadeDuration = 0.08
    @AppStorage(Settings.liquidGlassTransparencyKey)
    private var liquidGlassTransparency = "standard"

    /// デザイン選択肢はLiquid Glass／既存の2つ。
    /// Liquid Glass時はタブバーだけ公式風の自前浮遊
    /// カプセルになり、他は通常のLiquid Glass
    private var designSelection: Binding<String> {
        Binding(
            get: { liquidGlass ? "liquid" : "classic" },
            set: { liquidGlass = $0 != "classic" })
    }
    @AppStorage(Settings.initialMusicTabIsLibraryKey)
    private var initialMusicTabIsLibrary = false
    @AppStorage(Settings.musicArtworkQualityKey)
    private var musicArtworkQuality = 720
    @AppStorage(Settings.musicArtworkMatchAspectKey)
    private var musicArtworkMatchAspect = false
    @AppStorage(Settings.musicAmbientBackgroundKey)
    private var musicAmbientBackground = true
    /// スペースモードのトグル表示値。保存値は切替演出の
    /// フラッシュ瞬間にRootViewが書き換えるため、ここは
    /// 表示用に持ち、操作時は切替要求だけを出す
    @State private var spaceMode = Settings.spaceMode
    @State private var spaceSwitchTask: Task<Void, Never>?
    @AppStorage(Settings.musicArtworkAnimationKey)
    private var musicArtworkAnimation = true
    @AppStorage(Settings.artworkTransitionKey)
    private var artworkTransition = "shuffle"
    @AppStorage(Settings.musicPlaylistIconFollowTrackKey)
    private var playlistIconFollowTrack = false
    @AppStorage(Settings.musicCrossfadeKey)
    private var musicCrossfade = false
    @AppStorage(Settings.musicGaplessKey)
    private var musicGapless = false
    @AppStorage(Settings.musicCommentsKey)
    private var musicComments = true
    @AppStorage(Settings.appLanguageKey)
    private var appLanguage = Settings.defaultAppLanguage
    @AppStorage(Settings.commentTranslationLanguageKey)
    private var commentTranslationLanguage =
        Settings.defaultCommentTranslationLanguage
    @AppStorage(Settings.commentPretranslateKey)
    private var commentPretranslate = true
    // bot対策
    @State private var rateLimit = Settings.rateLimitEnabled
    @State private var cooldown = Settings.cooldownEnabled
    // ダウンロード
    @AppStorage(Settings.musicCacheEnabledKey)
    private var musicCacheEnabled = true
    // 履歴
    @AppStorage(Settings.metalHUDEnabledKey)
    private var metalHUD = false
    @AppStorage(Settings.requestHistoryEnabledKey)
    private var requestHistory = false
    @AppStorage(Settings.trafficHUDEnabledKey)
    private var trafficHUD = false
    @AppStorage(Settings.requestTickerEnabledKey)
    private var requestTicker = false
    // 公式風タブバー実験設定（設定→その他→実験）
    @AppStorage(Settings.officialTabDarkTintKey)
    private var officialTabDarkTint = YTExperimentDefaults.officialTabDarkTint
    @AppStorage(Settings.officialTabDarkGlossTopKey)
    private var officialTabDarkGlossTop =
        YTExperimentDefaults.officialTabDarkGlossTop
    @AppStorage(Settings.officialTabDarkGlossMiddleKey)
    private var officialTabDarkGlossMiddle =
        YTExperimentDefaults.officialTabDarkGlossMiddle
    @AppStorage(Settings.officialTabDarkGlossBottomKey)
    private var officialTabDarkGlossBottom =
        YTExperimentDefaults.officialTabDarkGlossBottom
    @AppStorage(Settings.officialTabDarkRimTopKey)
    private var officialTabDarkRimTop =
        YTExperimentDefaults.officialTabDarkRimTop
    @AppStorage(Settings.officialTabDarkRimMiddleKey)
    private var officialTabDarkRimMiddle =
        YTExperimentDefaults.officialTabDarkRimMiddle
    @AppStorage(Settings.officialTabDarkRimBottomKey)
    private var officialTabDarkRimBottom =
        YTExperimentDefaults.officialTabDarkRimBottom
    @AppStorage(Settings.officialTabDarkPillKey)
    private var officialTabDarkPill = YTExperimentDefaults.officialTabDarkPill
    @AppStorage(Settings.officialTabDarkPillRimKey)
    private var officialTabDarkPillRim =
        YTExperimentDefaults.officialTabDarkPillRim
    @AppStorage(Settings.officialTabDarkShadowKey)
    private var officialTabDarkShadow =
        YTExperimentDefaults.officialTabDarkShadow
    @AppStorage(Settings.officialTabLightTintKey)
    private var officialTabLightTint = YTExperimentDefaults.officialTabLightTint
    @AppStorage(Settings.officialTabLightGlossTopKey)
    private var officialTabLightGlossTop =
        YTExperimentDefaults.officialTabLightGlossTop
    @AppStorage(Settings.officialTabLightGlossMiddleKey)
    private var officialTabLightGlossMiddle =
        YTExperimentDefaults.officialTabLightGlossMiddle
    @AppStorage(Settings.officialTabLightGlossBottomKey)
    private var officialTabLightGlossBottom =
        YTExperimentDefaults.officialTabLightGlossBottom
    @AppStorage(Settings.officialTabLightRimTopKey)
    private var officialTabLightRimTop =
        YTExperimentDefaults.officialTabLightRimTop
    @AppStorage(Settings.officialTabLightRimMiddleKey)
    private var officialTabLightRimMiddle =
        YTExperimentDefaults.officialTabLightRimMiddle
    @AppStorage(Settings.officialTabLightRimBottomKey)
    private var officialTabLightRimBottom =
        YTExperimentDefaults.officialTabLightRimBottom
    @AppStorage(Settings.officialTabLightPillKey)
    private var officialTabLightPill = YTExperimentDefaults.officialTabLightPill
    @AppStorage(Settings.officialTabLightPillRimKey)
    private var officialTabLightPillRim =
        YTExperimentDefaults.officialTabLightPillRim
    @AppStorage(Settings.officialTabLightShadowKey)
    private var officialTabLightShadow =
        YTExperimentDefaults.officialTabLightShadow
    @AppStorage(Settings.officialTabSaturationKey)
    private var officialTabSaturation =
        YTExperimentDefaults.officialTabSaturation
    @AppStorage(Settings.officialTabRimWidthKey)
    private var officialTabRimWidth = YTExperimentDefaults.officialTabRimWidth
    @AppStorage(Settings.officialTabPillRimWidthKey)
    private var officialTabPillRimWidth =
        YTExperimentDefaults.officialTabPillRimWidth
    @AppStorage(Settings.officialTabInactiveIconOpacityKey)
    private var officialTabInactiveIconOpacity =
        YTExperimentDefaults.officialTabInactiveIconOpacity
    @State private var storageSizeText = ""
    @State private var settingsInfo: SettingsInfo?
    @State private var playlistDebug = Settings.playlistDebug
    @State private var playlistDebugLoading = false
    // 診断クリア後の再描画用
    @State private var diagRevision = 0
    @State private var diagExportURL: URL? = nil
    // リンクから追加したプレイリスト（設定→その他）
    @State private var linkedPlaylists = LinkedPlaylists.all()
    @State private var linkedPlaylistInput = ""
    @State private var linkedPlaylistError: String?
    @State private var linkedPlaylistAdding = false
    @State private var experimentCopied = false
    @State private var skipPreviewTrigger = 0
    // その他（更新確認）
    @State private var updateChecking = false
    @State private var updateMessage: String?
    @State private var updateAvailable = false

    private let rateOptions: [Double] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        NavigationStack {
            Form {
                // オフラインモードはYTLite／Music共通のため、
                // カテゴリとは分けて設定トップの一番上に置く
                Section {
                    Toggle(isOn: $offlineMode) {
                        HStack(spacing: 2) {
                            Text(verbatim: L("オフラインモード"))
                            SettingsInfoButton {
                            settingsInfo = SettingsInfo(
                                title: L("オフラインモード"),
                                message: L("ONの間はYTLiteとMusicの通信を止め、キャッシュ済みの内容だけで表示・再生します。"))
                            }
                        }
                    }
                        .onChange(of: offlineMode) { _, value in
                            Settings.offlineModeEnabled = value
                        }
                }
                Section {
                    NavigationLink(L("アカウント")) { SettingsAccountPage(sheet: self) }
                    NavigationLink(L("再生")) { SettingsPlaybackPage(sheet: self) }
                    NavigationLink(L("表示")) { SettingsDisplayPage(sheet: self) }
                    NavigationLink(L("音楽")) { SettingsMusicPage(sheet: self) }
                    NavigationLink(L("ウィジェット")) { SettingsWidgetPage(sheet: self) }
                    NavigationLink(L("その他")) { SettingsOtherPage(sheet: self) }
                }
                Section {
                    storageLink
                    NavigationLink(L("診断")) { SettingsDiagnosticsPage(sheet: self) }
                }
            }
            .scrollContentBackground(.hidden)
            .listRowBackground(YTColor.surface)
            .background(YTColor.background)
            .tint(YTColor.blue)
            .navigationTitle(LK("設定"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(YTColor.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("完了")) { dismiss() }
                        .foregroundColor(YTColor.primaryText)
                }
                .ytToolbarGlass(liquidGlass)
            }
        }
        .onDisappear {
            loginTask?.cancel()
            loginTask = nil
        }
        .sheet(item: $settingsInfo) { info in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(info.title)
                        .font(.headline)
                        .foregroundColor(YTColor.primaryText)
                    Spacer()
                    Button(L("閉じる")) { settingsInfo = nil }
                        .font(.subheadline.weight(.semibold))
                }
                Text(info.message)
                    .font(.subheadline)
                    .foregroundColor(YTColor.secondaryText)
                Spacer()
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .presentationDetents([.medium])
            .ytSheetBackground()
        }
    }

    private func infoHeader(_ title: String,
                            _ message: String) -> some View {
        HStack(spacing: 2) {
            Text(verbatim: title)
            SettingsInfoButton {
                settingsInfo = SettingsInfo(title: title,
                                            message: message)
            }
        }
    }

    // MARK: カテゴリ別ページ

    fileprivate var playbackPage: some View {
        Form {
            playbackSection
            botSection
        }
        .animation(.easeInOut(duration: 0.2), value: backgroundPlayback)
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("再生"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
    }

    fileprivate var displayPage: some View {
        Form {
            displaySection
        }
        .animation(.easeInOut(duration: 0.2), value: liquidGlass)
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("表示"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
    }


    fileprivate var musicPage: some View {
        Form {
            musicSection
            Section {
                NavigationLink(L("リンクから追加したプレイリスト")) {
                    SettingsLinkedPlaylistsPage(sheet: self)
                }
            }
            lyricsSection
            musicArtworkSection
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("音楽"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
    }


    fileprivate var widgetPage: some View {
        Form {
            widgetSection(slot: 1, config: $widgetConfig1,
                          sizeKey: $widgetSizeKey1)
            widgetSection(slot: 2, config: $widgetConfig2,
                          sizeKey: $widgetSizeKey2)
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("ウィジェット"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
        .onChange(of: widgetConfig1) { _, value in
            MusicWidgetStore.saveConfig(value, slot: 1)
            WidgetCenter.shared.reloadAllTimelines()
        }
        .onChange(of: widgetConfig2) { _, value in
            MusicWidgetStore.saveConfig(value, slot: 2)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func widgetSection(
        slot: Int,
        config: Binding<MusicWidgetConfig>,
        sizeKey: Binding<String>
    ) -> some View {
        Section(L("ウィジェット") + " \(slot)") {
            // 二列チェックマーク式で縦幅を抑える。
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 18),
                          GridItem(.flexible(), spacing: 18)],
                alignment: .leading, spacing: 4
            ) {
                widgetCheck(
                    L("アートワーク"),
                    isOn: widgetPartBinding(
                        config, part: .artwork,
                        sizeKey: sizeKey.wrappedValue))
                widgetCheck(
                    L("曲名"),
                    isOn: widgetPartBinding(
                        config, part: .title,
                        sizeKey: sizeKey.wrappedValue))
                widgetCheck(
                    L("アーティスト"),
                    isOn: widgetPartBinding(
                        config, part: .artist,
                        sizeKey: sizeKey.wrappedValue))
                widgetCheck(
                    L("前の曲"),
                    isOn: widgetPartBinding(
                        config, part: .previous,
                        sizeKey: sizeKey.wrappedValue))
                widgetCheck(
                    L("再生"),
                    isOn: widgetPartBinding(
                        config, part: .playPause,
                        sizeKey: sizeKey.wrappedValue))
                widgetCheck(
                    L("次の曲"),
                    isOn: widgetPartBinding(
                        config, part: .next,
                        sizeKey: sizeKey.wrappedValue))
                widgetCheck(
                    L("進捗バー"),
                    isOn: widgetPartBinding(
                        config, part: .progress,
                        sizeKey: sizeKey.wrappedValue))
                widgetCheck(
                    L("ぼかし背景"),
                    isOn: Binding(
                        get: {
                            config.wrappedValue
                                .blurredBackground(
                                    sizeKey:
                                        sizeKey.wrappedValue)
                        },
                        set: {
                            config.wrappedValue
                                .setBlurredBackground(
                                    $0,
                                    sizeKey:
                                        sizeKey.wrappedValue)
                        }))
            }
            .padding(.vertical, 2)
            WidgetBackgroundDimRow(
                config: config,
                sizeKey: sizeKey.wrappedValue)
            WidgetLayoutEditor(config: config,
                               sizeKey: sizeKey)
        }
    }

    /// サイズ別の表示ON/OFFバインディング
    private func widgetPartBinding(
        _ config: Binding<MusicWidgetConfig>,
        part: MusicWidgetPart,
        sizeKey: String
    ) -> Binding<Bool> {
        Binding(
            get: {
                config.wrappedValue.isVisible(
                    part: part, sizeKey: sizeKey)
            },
            set: {
                config.wrappedValue.setVisible(
                    $0, part: part, sizeKey: sizeKey)
            })
    }

    private func widgetCheck(
        _ title: String,
        isOn: Binding<Bool>
    ) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .foregroundStyle(YTColor.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(YTColor.blue)
                    .opacity(isOn.wrappedValue ? 1 : 0.15)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 5)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(
            isOn.wrappedValue ? .isSelected : [])
    }

    fileprivate var otherPage: some View {
        Form {
            Section {
                NavigationLink(L("実験")) { SettingsExperimentPage(sheet: self) }
            }
            downloadSection
            otherSection
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("その他"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
    }

    /// 診断。設定トップのストレージ管理の下に置く
    /// （その他の中だと階層が深く、実機確認のたびに
    /// 掘ることになるため）
    fileprivate var diagnosticsPage: some View {
        Form {
            Section {
                NavigationLink(L("通信")) { SettingsNetworkPage(sheet: self) }
            }
            diagnosticsSection
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("診断"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
        // 開いた時点で最新診断を読む
        .onAppear {
            diagRevision += 1
            playlistDebug = Settings.playlistDebug
        }
    }

    /// 通信。HUD・リクエスト履歴とそのプレビュー
    fileprivate var networkPage: some View {
        let _ = diagRevision
        // 未書き出し分も含むメモリ側の現在値を見る
        let snapshot = RequestHistory.snapshot()
        let history = snapshot.lines
        let polling = snapshot.polling
        return Form {
            Section {
                Toggle(LK("リクエスト履歴記録"),
                       isOn: $requestHistory)
                Toggle(LK("通信量HUD"), isOn: $trafficHUD)
                Toggle(LK("リアルタイム通信表示"),
                       isOn: $requestTicker)
            } header: {
                infoHeader(L("通信"), L("通信量HUDは指で移動できる。端末全体の通信量のため他アプリ分も混ざるが、加算はアプリ表示中とPiP／バックグラウンド再生中だけ。"))
            }
            Section {
                HStack {
                    Text(verbatim: Lf(
                        "履歴%@件・ポーリング%@件",
                        "\(history.count)", "\(polling)"))
                        .font(.caption)
                        .foregroundColor(.gray)
                    Spacer()
                    Button {
                        diagRevision += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .accessibilityLabel(L("再読み込み"))
                    }
                }
                Button(L("履歴をコピー")) {
                    UIPasteboard.general.string =
                        RequestHistory.text()
                }
                Button(L("履歴をtxtでエクスポート")) {
                    let url = FileManager.default
                        .temporaryDirectory
                        .appendingPathComponent(
                            "ytlite-history.txt")
                    try? RequestHistory.text().write(
                        to: url, atomically: true,
                        encoding: .utf8)
                    diagExportURL = url
                }
                .sheet(isPresented: Binding(
                    get: { diagExportURL != nil },
                    set: { if !$0 { diagExportURL = nil } })) {
                    if let diagExportURL {
                        ShareLink(item: diagExportURL) {
                            Text(verbatim: L("共有"))
                        }
                        .presentationDetents([.height(160)])
                    }
                }
                Button(L("履歴をクリア"), role: .destructive) {
                    RequestHistory.clear()
                    diagRevision += 1
                }
            }
            Section(LK("プレビュー")) {
                if history.isEmpty {
                    Text(verbatim: L("記録なし"))
                        .font(.caption)
                        .foregroundColor(.gray)
                } else {
                    Text(verbatim: history
                        .joined(separator: "\n"))
                        .font(.system(size: 10,
                                      design: .monospaced))
                        .lineSpacing(1)
                        .foregroundColor(.gray)
                        .textSelection(.enabled)
                        .listRowInsets(EdgeInsets(
                            top: 6, leading: 12,
                            bottom: 6, trailing: 12))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("通信"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background,
                           for: .navigationBar)
    }

    /// リンクから追加したプレイリストの管理。
    /// 別アカウントの限定公開・共同制作者プレイリストは
    /// デバイスコードの一覧に返らないため、共有リンクの
    /// list= のIDだけを覚えて一覧へ統合する。追加時は
    /// タイトル等を取得できてから保存し、取得できない
    /// リンクは追加しない（誤ったIDを残さないため）
    fileprivate var linkedPlaylistsPage: some View {
        Form {
            Section {
                TextField(LK("共有リンクまたはプレイリストID"),
                          text: $linkedPlaylistInput,
                          axis: .vertical)
                    .lineLimit(1...3)
                    .font(.caption)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button {
                    addLinkedPlaylist()
                } label: {
                    HStack {
                        Text(verbatim: L("追加"))
                        if linkedPlaylistAdding {
                            ProgressView()
                        }
                    }
                }
                .disabled(linkedPlaylistAdding
                    || linkedPlaylistInput
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        .isEmpty)
                if let linkedPlaylistError {
                    Text(linkedPlaylistError)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            } header: {
                infoHeader(L("リンクから追加したプレイリスト"),
                           L("共有リンクのlist=のIDだけを覚えます。追加したプレイリストはマイページとMusicライブラリの一覧に並びます。"))
            }
            Section {
                if linkedPlaylists.isEmpty {
                    Text(verbatim: L("追加したプレイリストはありません"))
                        .foregroundColor(.gray)
                } else {
                    ForEach(linkedPlaylists) { playlist in
                        HStack(spacing: 12) {
                            ZStack {
                                Rectangle()
                                    .fill(YTColor.placeholder)
                                // 86pt枠×3倍（マイページの
                                // プレイリスト行と同じ理由で258）
                                CachedImage(
                                    url: playlist.thumbnailURL,
                                    maxPixelSize: 258)
                            }
                            .frame(width: 86, height: 48)
                            .clipped()
                            .cornerRadius(6)
                            VStack(alignment: .leading,
                                   spacing: 2) {
                                Text(playlist.title)
                                    .lineLimit(2)
                                if let count =
                                    playlist.videoCountText {
                                    Text(count)
                                        .font(.caption2)
                                        .foregroundColor(.gray)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .swipeActions(edge: .trailing,
                                      allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                LinkedPlaylists.remove(
                                    id: playlist.id)
                                linkedPlaylists =
                                    LinkedPlaylists.all()
                                onChange()
                            } label: {
                                Label(L("削除"),
                                      systemImage: "trash")
                            }
                            // 全体のtintがdestructiveの赤背景を
                            // 上書きするため赤を明示する
                            .tint(.red)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("リンクから追加したプレイリスト"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
        .onAppear {
            linkedPlaylists = LinkedPlaylists.all()
        }
    }

    private func addLinkedPlaylist() {
        guard let id = LinkedPlaylists.playlistID(
            from: linkedPlaylistInput) else {
            linkedPlaylistError =
                L("リンクからプレイリストIDを読み取れませんでした。")
            return
        }
        guard !LinkedPlaylists.contains(id) else {
            linkedPlaylistError =
                L("このプレイリストは追加済みです。")
            return
        }
        linkedPlaylistError = nil
        linkedPlaylistAdding = true
        Task {
            let item = await InnerTubeData()
                .playlistMetadata(id: id)
            linkedPlaylistAdding = false
            guard let item else {
                linkedPlaylistError =
                    L("プレイリストを取得できませんでした。リンクを確認してください。")
                return
            }
            guard LinkedPlaylists.add(item) else {
                linkedPlaylistError =
                    L("このプレイリストは追加済みです。")
                return
            }
            linkedPlaylists = LinkedPlaylists.all()
            linkedPlaylistInput = ""
            onChange()
        }
    }

    fileprivate var experimentPage: some View {
        Form {
            Section {
                Button {
                    UIPasteboard.general.string =
                        experimentChangedText
                    experimentCopied = true
                    Task {
                        try? await Task.sleep(
                            nanoseconds: 2_000_000_000)
                        experimentCopied = false
                    }
                } label: {
                    Label {
                        Text(verbatim: experimentCopied
                             ? L("コピーしました")
                             : experimentChangedCount == 0
                                ? L("変更した項目はありません")
                                : Lf("変更した項目だけコピー（%@件）",
                                     "\(experimentChangedCount)"))
                    } icon: {
                        Image(systemName: experimentCopied
                              ? "checkmark" : "doc.on.doc")
                    }
                }
                .disabled(experimentChangedCount == 0)
            } header: {
                infoHeader(L("実験"),
                           L("初期値と違う項目だけをコピーします。"))
            }
            Section {
                DisclosureGroup(L("スキップアニメーション")) {
                HStack {
                    Spacer()
                    SkipTrianglesView(direction: 1, trigger: skipPreviewTrigger)
                    Spacer()
                    Button(L("プレビュー")) { skipPreviewTrigger += 1 }
                }
                OfficialTabBarValueRow(title: L("間隔"), value: $skipSpacing, defaultValue: 9, range: 0...20, step: 0.1)
                OfficialTabBarValueRow(title: L("速度（秒）"), value: $skipDuration, defaultValue: 0.45, range: 0.1...1, step: 0.01)
                OfficialTabBarValueRow(title: L("端縮小開始"), value: $skipEdgeFadeStart, defaultValue: 0, range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(title: L("端縮小時間"), value: $skipEdgeFadeDuration, defaultValue: 0.08, range: 0.01...1, step: 0.01)
                OfficialTabBarValueRow(title: L("元内が進む遅れ"), value: $skipMoveDelay, defaultValue: 0, range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(title: L("元内が進む速さ"), value: $skipMoveSpeed, defaultValue: 1, range: 0.3...3, step: 0.05)
                OfficialTabBarValueRow(title: L("新内ズーム開始"), value: $skipDelay, defaultValue: 0.65, range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(title: L("新内ズーム時間"), value: $skipInnerFadeDuration, defaultValue: 0.35, range: 0.01...1, step: 0.01)
                }
            } header: {
                Text(verbatim: L("Music"))
            }
            if liquidGlass {
            Section {
                DisclosureGroup(L("公式風タブバー（ダーク）")) {
                OfficialTabBarValueRow(
                    title: L("黒tint濃さ"),
                    value: $officialTabDarkTint,
                    defaultValue: YTExperimentDefaults.officialTabDarkTint,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("光沢・上（白）"),
                    value: $officialTabDarkGlossTop,
                    defaultValue: YTExperimentDefaults.officialTabDarkGlossTop,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("光沢・中（白）"),
                    value: $officialTabDarkGlossMiddle,
                    defaultValue:
                        YTExperimentDefaults.officialTabDarkGlossMiddle,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("光沢・下（黒）"),
                    value: $officialTabDarkGlossBottom,
                    defaultValue:
                        YTExperimentDefaults.officialTabDarkGlossBottom,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("縁・上（白）"),
                    value: $officialTabDarkRimTop,
                    defaultValue: YTExperimentDefaults.officialTabDarkRimTop,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("縁・中（白）"),
                    value: $officialTabDarkRimMiddle,
                    defaultValue: YTExperimentDefaults.officialTabDarkRimMiddle,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("縁・下（白）"),
                    value: $officialTabDarkRimBottom,
                    defaultValue: YTExperimentDefaults.officialTabDarkRimBottom,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("ピル（白）"),
                    value: $officialTabDarkPill,
                    defaultValue: YTExperimentDefaults.officialTabDarkPill,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("ピル縁（白）"),
                    value: $officialTabDarkPillRim,
                    defaultValue: YTExperimentDefaults.officialTabDarkPillRim,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("影（黒）"),
                    value: $officialTabDarkShadow,
                    defaultValue: YTExperimentDefaults.officialTabDarkShadow,
                    range: 0...0.6, step: 0.01)
                            }
            } header: {
                infoHeader(L("公式風タブバー（ダーク）"), L("Liquid Glass時のタブバーだけに効く。値は保存され、変更はすぐ反映される。"))
            }
            Section {
                DisclosureGroup(L("公式風タブバー（ライト）")) {
                OfficialTabBarValueRow(
                    title: L("白tint濃さ"),
                    value: $officialTabLightTint,
                    defaultValue: YTExperimentDefaults.officialTabLightTint,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("光沢・上（白）"),
                    value: $officialTabLightGlossTop,
                    defaultValue: YTExperimentDefaults.officialTabLightGlossTop,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("光沢・中（白）"),
                    value: $officialTabLightGlossMiddle,
                    defaultValue:
                        YTExperimentDefaults.officialTabLightGlossMiddle,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("光沢・下（黒）"),
                    value: $officialTabLightGlossBottom,
                    defaultValue:
                        YTExperimentDefaults.officialTabLightGlossBottom,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("縁・上（白）"),
                    value: $officialTabLightRimTop,
                    defaultValue: YTExperimentDefaults.officialTabLightRimTop,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("縁・中（白）"),
                    value: $officialTabLightRimMiddle,
                    defaultValue:
                        YTExperimentDefaults.officialTabLightRimMiddle,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("縁・下（白）"),
                    value: $officialTabLightRimBottom,
                    defaultValue:
                        YTExperimentDefaults.officialTabLightRimBottom,
                    range: 0...0.9, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("ピル（黒）"),
                    value: $officialTabLightPill,
                    defaultValue: YTExperimentDefaults.officialTabLightPill,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("ピル縁（白）"),
                    value: $officialTabLightPillRim,
                    defaultValue: YTExperimentDefaults.officialTabLightPillRim,
                    range: 0...0.5, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("影（黒）"),
                    value: $officialTabLightShadow,
                    defaultValue: YTExperimentDefaults.officialTabLightShadow,
                    range: 0...0.6, step: 0.01)
                            }
            } header: {
                Text(verbatim: L("公式風タブバー（ライト）"))
            }
            Section {
                DisclosureGroup(L("公式風タブバー（共通）")) {
                OfficialTabBarValueRow(
                    title: L("彩度"),
                    value: $officialTabSaturation,
                    defaultValue: YTExperimentDefaults.officialTabSaturation,
                    range: 0.5...2, step: 0.01)
                OfficialTabBarValueRow(
                    title: L("縁の太さ"),
                    value: $officialTabRimWidth,
                    defaultValue: YTExperimentDefaults.officialTabRimWidth,
                    range: 0...3, step: 0.05)
                OfficialTabBarValueRow(
                    title: L("ピル縁の太さ"),
                    value: $officialTabPillRimWidth,
                    defaultValue: YTExperimentDefaults.officialTabPillRimWidth,
                    range: 0...3, step: 0.05)
                OfficialTabBarValueRow(
                    title: L("非選択アイコンの不透明度"),
                    value: $officialTabInactiveIconOpacity,
                    defaultValue:
                        YTExperimentDefaults.officialTabInactiveIconOpacity,
                    range: 0...1, step: 0.01)
                            }
            } header: {
                Text(verbatim: L("公式風タブバー（共通）"))
            }
            }
            Section {
                if liquidGlass {
                    Button(L("公式風タブバーを初期値に戻す"),
                           role: .destructive) {
                        resetOfficialTabBarValues()
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("実験"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(L("完了")) {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil, from: nil, for: nil)
                }
            }
        }
    }

    /// 実験の全項目（セクション・項目名・現在値・初期値）。
    /// 変更した項目だけのコピー用で、項目名が重なる
    /// ダーク／ライト等もセクション名で区別できる形にする
    private var experimentValueGroups:
        [(section: String,
          items: [(title: String, value: Double,
                   defaultValue: Double)])] {
        [
            (L("スキップアニメーション"), [
                (L("間隔"), skipSpacing, 9),
                (L("速度（秒）"), skipDuration, 0.45),
                (L("端縮小開始"), skipEdgeFadeStart, 0),
                (L("端縮小時間"), skipEdgeFadeDuration, 0.08),
                (L("元内が進む遅れ"), skipMoveDelay, 0),
                (L("元内が進む速さ"), skipMoveSpeed, 1),
                (L("新内ズーム開始"), skipDelay, 0.65),
                (L("新内ズーム時間"), skipInnerFadeDuration, 0.35),
            ]),
            (L("公式風タブバー（ダーク）"), [
                (L("黒tint濃さ"), officialTabDarkTint,
                 YTExperimentDefaults.officialTabDarkTint),
                (L("光沢・上（白）"),
                 officialTabDarkGlossTop,
                 YTExperimentDefaults.officialTabDarkGlossTop),
                (L("光沢・中（白）"),
                 officialTabDarkGlossMiddle,
                 YTExperimentDefaults.officialTabDarkGlossMiddle),
                (L("光沢・下（黒）"),
                 officialTabDarkGlossBottom,
                 YTExperimentDefaults.officialTabDarkGlossBottom),
                (L("縁・上（白）"),
                 officialTabDarkRimTop,
                 YTExperimentDefaults.officialTabDarkRimTop),
                (L("縁・中（白）"),
                 officialTabDarkRimMiddle,
                 YTExperimentDefaults.officialTabDarkRimMiddle),
                (L("縁・下（白）"),
                 officialTabDarkRimBottom,
                 YTExperimentDefaults.officialTabDarkRimBottom),
                (L("ピル（白）"), officialTabDarkPill,
                 YTExperimentDefaults.officialTabDarkPill),
                (L("ピル縁（白）"),
                 officialTabDarkPillRim,
                 YTExperimentDefaults.officialTabDarkPillRim),
                (L("影（黒）"), officialTabDarkShadow,
                 YTExperimentDefaults.officialTabDarkShadow),
            ]),
            (L("公式風タブバー（ライト）"), [
                (L("白tint濃さ"), officialTabLightTint,
                 YTExperimentDefaults.officialTabLightTint),
                (L("光沢・上（白）"),
                 officialTabLightGlossTop,
                 YTExperimentDefaults.officialTabLightGlossTop),
                (L("光沢・中（白）"),
                 officialTabLightGlossMiddle,
                 YTExperimentDefaults.officialTabLightGlossMiddle),
                (L("光沢・下（黒）"),
                 officialTabLightGlossBottom,
                 YTExperimentDefaults.officialTabLightGlossBottom),
                (L("縁・上（白）"),
                 officialTabLightRimTop,
                 YTExperimentDefaults.officialTabLightRimTop),
                (L("縁・中（白）"),
                 officialTabLightRimMiddle,
                 YTExperimentDefaults.officialTabLightRimMiddle),
                (L("縁・下（白）"),
                 officialTabLightRimBottom,
                 YTExperimentDefaults.officialTabLightRimBottom),
                (L("ピル（黒）"), officialTabLightPill,
                 YTExperimentDefaults.officialTabLightPill),
                (L("ピル縁（白）"),
                 officialTabLightPillRim,
                 YTExperimentDefaults.officialTabLightPillRim),
                (L("影（黒）"), officialTabLightShadow,
                 YTExperimentDefaults.officialTabLightShadow),
            ]),
            (L("公式風タブバー（共通）"), [
                (L("彩度"), officialTabSaturation,
                 YTExperimentDefaults.officialTabSaturation),
                (L("縁の太さ"), officialTabRimWidth,
                 YTExperimentDefaults.officialTabRimWidth),
                (L("ピル縁の太さ"),
                 officialTabPillRimWidth,
                 YTExperimentDefaults.officialTabPillRimWidth),
                (L("非選択アイコンの不透明度"),
                 officialTabInactiveIconOpacity,
                 YTExperimentDefaults.officialTabInactiveIconOpacity),
            ]),
        ]
    }

    /// 初期値と違う項目だけ。表示（小数2桁）で同じに
    /// 見える微差は変更に数えない
    private var experimentChangedGroups:
        [(section: String,
          items: [(title: String, value: Double,
                   defaultValue: Double)])] {
        experimentValueGroups.compactMap { group in
            let changed = group.items.filter {
                experimentFormatted($0.value)
                    != experimentFormatted($0.defaultValue)
            }
            guard !changed.isEmpty else { return nil }
            return (section: group.section, items: changed)
        }
    }

    private var experimentChangedCount: Int {
        experimentChangedGroups.reduce(0) { $0 + $1.items.count }
    }

    private var experimentChangedText: String {
        experimentChangedGroups.map { group in
            ([group.section] + group.items.map { item in
                "\(item.title): "
                    + experimentFormatted(item.value)
                    + " (" + String(
                        format: L("初期値 %@"),
                        experimentFormatted(item.defaultValue))
                    + ")"
            }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// 小数2桁を基本に、数値入力でそれより細かく
    /// 入れた値は末尾の0だけ落として残す
    private func experimentFormatted(_ number: Double) -> String {
        var text = String(format: "%.4f", number)
        while text.hasSuffix("0"),
              let dot = text.lastIndex(of: "."),
              text.distance(from: dot, to: text.endIndex) > 3 {
            text.removeLast()
        }
        return text
    }

    private func resetOfficialTabBarValues() {
        officialTabDarkTint = YTExperimentDefaults.officialTabDarkTint
        officialTabDarkGlossTop = YTExperimentDefaults.officialTabDarkGlossTop
        officialTabDarkGlossMiddle =
            YTExperimentDefaults.officialTabDarkGlossMiddle
        officialTabDarkGlossBottom =
            YTExperimentDefaults.officialTabDarkGlossBottom
        officialTabDarkRimTop = YTExperimentDefaults.officialTabDarkRimTop
        officialTabDarkRimMiddle = YTExperimentDefaults.officialTabDarkRimMiddle
        officialTabDarkRimBottom = YTExperimentDefaults.officialTabDarkRimBottom
        officialTabDarkPill = YTExperimentDefaults.officialTabDarkPill
        officialTabDarkPillRim = YTExperimentDefaults.officialTabDarkPillRim
        officialTabDarkShadow = YTExperimentDefaults.officialTabDarkShadow
        officialTabLightTint = YTExperimentDefaults.officialTabLightTint
        officialTabLightGlossTop = YTExperimentDefaults.officialTabLightGlossTop
        officialTabLightGlossMiddle =
            YTExperimentDefaults.officialTabLightGlossMiddle
        officialTabLightGlossBottom =
            YTExperimentDefaults.officialTabLightGlossBottom
        officialTabLightRimTop = YTExperimentDefaults.officialTabLightRimTop
        officialTabLightRimMiddle =
            YTExperimentDefaults.officialTabLightRimMiddle
        officialTabLightRimBottom =
            YTExperimentDefaults.officialTabLightRimBottom
        officialTabLightPill = YTExperimentDefaults.officialTabLightPill
        officialTabLightPillRim = YTExperimentDefaults.officialTabLightPillRim
        officialTabLightShadow = YTExperimentDefaults.officialTabLightShadow
        officialTabSaturation = YTExperimentDefaults.officialTabSaturation
        officialTabRimWidth = YTExperimentDefaults.officialTabRimWidth
        officialTabPillRimWidth = YTExperimentDefaults.officialTabPillRimWidth
        officialTabInactiveIconOpacity =
            YTExperimentDefaults.officialTabInactiveIconOpacity
    }


    fileprivate var accountPage: some View {
        Form {
            accountSection
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("アカウント"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showCookieLogin) {
            CookieLoginView {
                cookieLoggedIn = CookieAuth.isLoggedIn
                showCookieLogin = false
                onChange()
            }
        }
        .toolbarBackground(YTColor.background, for: .navigationBar)
        .task {
            if oauthLoggedIn || cookieLoggedIn {
                accountInfo = await InnerTubeData().account()
            }
        }
    }

    // MARK: bot対策

    private var botSection: some View {
        Section {
            Toggle(LK("レート制限"), isOn: $rateLimit)
                .onChange(of: rateLimit) { _, value in
                    Settings.rateLimitEnabled = value
                }
            Toggle(LK("クールダウン"), isOn: $cooldown)
                .onChange(of: cooldown) { _, value in
                    Settings.cooldownEnabled = value
                }
        } header: {
            infoHeader(L("bot対策"), L("bot判定されにくくするための仕組み。OFFにすると再生開始は速くなる場合があるが、判定されやすくなる。"))
        }
    }

    // MARK: 再生

    private var playbackSection: some View {
        Section(LK("再生")) {
            Picker(LK("デフォルト速度"), selection: $defaultRate) {
                ForEach(rateOptions, id: \.self) { rate in
                    Text(rate == 1.0 ? L("標準") : "\(rate.formatted())x").tag(rate)
                }
            }
            .onChange(of: defaultRate) { _, value in
                Settings.defaultRate = value
            }
            Toggle(LK("自動再生"), isOn: $autoplayNext)
                .onChange(of: autoplayNext) { _, value in
                    Settings.autoplayNext = value
                }
            Toggle(LK("バックグラウンド再生"), isOn: $backgroundPlayback)
                .onChange(of: backgroundPlayback) { _, value in
                    Settings.backgroundPlayback = value
                }
            Toggle(isOn: $mixWithOthers) {
                HStack(spacing: 2) {
                    Text(verbatim: L("他アプリと同時再生"))
                    SettingsInfoButton {
                    settingsInfo = SettingsInfo(
                        title: L("他アプリと同時再生"),
                        message: L("ONにすると他アプリの音声と同時に再生できるが、ロック画面やコントロールセンターのNowPlaying表示とリモコン操作が出なくなる。"))
                    }
                }
            }
                .onChange(of: mixWithOthers) { _, value in
                    Settings.mixWithOthers = value
                    try? AVAudioSession.sharedInstance().setCategory(
                        .playback, mode: .moviePlayback,
                        options: value ? [.mixWithOthers] : [])
                }
        }
    }

    // MARK: 音楽

    private var musicSection: some View {
        Section(LK("音楽")) {
            Toggle(isOn: $musicCrossfade) {
                HStack(spacing: 2) {
                    Text(verbatim: L("クロスフェード"))
                    SettingsInfoButton {
                        settingsInfo = SettingsInfo(
                            title: L("クロスフェード"),
                            message: L("ONにすると次曲を事前に読み込み、曲の終わり5秒で次曲の始まりと重ねてフェードします。手動スキップ・リピート1曲・終端へのシークでは通常通り切り替えます。"))
                    }
                }
            }
            Toggle(isOn: $musicGapless) {
                HStack(spacing: 2) {
                    Text(verbatim: L("ギャップレス再生"))
                    SettingsInfoButton {
                        settingsInfo = SettingsInfo(
                            title: L("ギャップレス再生"),
                            message: L("ONにすると次曲を事前に読み込み、曲の終端で重ねずにすぐ切り替えて曲間の無音を減らします。クロスフェードもONの場合はクロスフェードが優先されます。"))
                    }
                }
            }
            Toggle(isOn: $musicComments) {
                HStack(spacing: 2) {
                    Text(verbatim: L("コメントボタン"))
                    SettingsInfoButton {
                        settingsInfo = SettingsInfo(
                            title: L("コメントボタン"),
                            message: L("ONにすると、Music再生画面の下部にコメントボタンを出します。押すとアートワークと差し替えて、その曲のYouTubeコメントを表示します（閲覧のみ）。コメントの取得は開いた時だけ行います。"))
                    }
                }
            }
            Toggle(isOn: $imagelessEmojiOn) {
                HStack(spacing: 2) {
                    Text(verbatim: L("画像なし絵文字を表示"))
                    SettingsInfoButton {
                        settingsInfo = SettingsInfo(
                            title: L("画像なし絵文字を表示"),
                            message: L("画像が出せるカスタム絵文字は常時表示します。OFFにすると、コメントで画像が取れず□になる分だけ表示しません。"))
                    }
                }
            }
            Picker(LK("Music音質"), selection: $musicAudioQuality) {
                Text(verbatim: L("最高")).tag(0)
                Text(verbatim: L("256kbps以下")).tag(256)
                Text(verbatim: L("128kbps以下")).tag(128)
                Text(verbatim: L("64kbps以下")).tag(64)
            }
            .onChange(of: musicAudioQuality) { _, value in
                Settings.musicAudioQualityKbps = value
            }
        }
    }

    private var musicArtworkSection: some View {
        Section(LK("Musicアートワーク")) {
            Toggle(LK("アートワーク背景"),
                   isOn: $musicAmbientBackground)
            Toggle(isOn: $playlistIconFollowTrack) {
                HStack(spacing: 2) {
                    Text(verbatim: L("アイコンを再生中の曲にする"))
                    SettingsInfoButton {
                        settingsInfo = SettingsInfo(
                            title: L("アイコンを再生中の曲にする"),
                            message: L("ONにすると、再生元プレイリストのアイコンが再生中の曲のアートワークにフェードで切り替わります。OFFでは元のプレイリストアイコンのままです。"))
                    }
                }
            }
            // 横長サムネ等は正方形枠へ中央切り抜きせず、
            // 再生画面の枠自体を画像の縦横比にする
            // （表示だけの切り替えでキャッシュは増えない）
            Toggle(LK("画像比率に合わせる"),
                   isOn: $musicArtworkMatchAspect)
            Toggle(L("アートワーク遷移アニメーション"),
                   isOn: $musicArtworkAnimation)
            Picker(L("切り替えアニメーション"),
                   selection: $artworkTransition) {
                Text(L("オフ")).tag("existing")
                Text(L("クロスフェード")).tag("crossfade")
                Text(L("スライド")).tag("slide")
                Text(L("シャッフル")).tag("shuffle")
            }
            Picker(LK("Musicアートワーク画質"),
                   selection: $musicArtworkQuality) {
                Text("256px").tag(256)
                Text("544px").tag(544)
                Text("720px").tag(720)
                Text("1080px").tag(1080)
            }
            .onChange(of: musicArtworkQuality) { _, _ in
                // オフライン曲の保存済みアートワークも
                // 新しい設定画質で取り直す
                MusicCacheStore.shared.refreshArtworkIfNeeded()
            }
        }
    }

    // MARK: 歌詞

    private var lyricsSection: some View {
        Section {
            NavigationLink {
                LyricsProviderSettingsView()
            } label: {
                Text(verbatim: L("歌詞の取得順"))
            }
        } header: {
            infoHeader(L("歌詞"), L("Musicの歌詞をどの提供元から取るかの順番と有効/無効。"))
        }
    }


    /// スペースモード切替の予約。トグルの惑星つまみが
    /// 滑るのを見せてからシートを閉じ、閉じ切ってから
    /// RootViewへ切替演出を要求する。予約中に戻したら
    /// 取り消す。演出後に設定へは戻らない（切替先の
    /// 画面を見せるのが演出の目的のため）
    private func scheduleSpaceModeSwitch(to value: Bool) {
        spaceSwitchTask?.cancel()
        guard value != Settings.spaceMode else { return }
        spaceSwitchTask = Task { @MainActor in
            try? await Task.sleep(
                nanoseconds: 380_000_000)
            // 説明シートを読んでいる間は閉じない
            while settingsInfo != nil {
                try? await Task.sleep(
                    nanoseconds: 200_000_000)
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled else { return }
            dismiss()
            try? await Task.sleep(
                nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            SpaceModeSwitchCenter.shared.request(value)
        }
    }

    // MARK: 表示

    // 表示ページは項目が多いため、外観／フィードと起動／
    // Musicアートワーク／言語／通信に分けて出す
    private var displaySection: some View {
        Group {
            Section(LK("外観")) {
                HStack(spacing: 10) {
                    // 惑星アイコン。ONで光って少し大きくなる
                    ZStack {
                        Circle()
                            .fill(RadialGradient(
                                colors: [
                                    Color(red: 0.82, green: 0.90,
                                          blue: 0.96),
                                    Color(red: 0.30, green: 0.54,
                                          blue: 0.82),
                                    Color(red: 0.08, green: 0.20,
                                          blue: 0.48),
                                ],
                                center: UnitPoint(x: 0.32,
                                                  y: 0.30),
                                startRadius: 1, endRadius: 16))
                            .frame(width: 26, height: 26)
                        Ellipse()
                            .stroke(Color.white.opacity(
                                spaceMode ? 0.55 : 0.3),
                                    lineWidth: 1.1)
                            .frame(width: 37, height: 11)
                            .rotationEffect(.degrees(-16))
                    }
                    .scaleEffect(spaceMode ? 1.12 : 0.92)
                    .shadow(color: spaceMode
                            ? Color(red: 0.35, green: 0.55,
                                    blue: 0.95).opacity(0.5)
                            : .clear,
                            radius: 9)
                    .animation(.spring(response: 0.42,
                                       dampingFraction: 0.65),
                               value: spaceMode)
                    .accessibilityHidden(true)
                    HStack(spacing: 2) {
                        Text(verbatim: L("スペースモード"))
                            .fontWeight(spaceMode
                                        ? .semibold : .regular)
                        SettingsInfoButton {
                            settingsInfo = SettingsInfo(
                                title: L("スペースモード"),
                                message: L("ONにするとタブが無くなり、実物比の軌道を公転する太陽系をピンチやタップ飛行で航行する宇宙UIになります。ホームは地球、探すは火星、ライブラリは木星、設定は土星で、近づくとプレイリストが衛星、曲が星として同じ空間に現れます。おすすめ曲の彗星やキュー小惑星帯も流れます。切り替えると設定シートが閉じて切替演出が流れます。描画負荷が増えるため、発熱や電池消費が気になる場合はOFFにしてください。"))
                        }
                    }
                    Spacer()
                    Toggle("", isOn: $spaceMode)
                        .labelsHidden()
                        .toggleStyle(SpaceModeToggleStyle())
                }
                // ONの間、行の背景に星雲と星を敷く
                .listRowBackground(
                    ZStack {
                        if spaceMode {
                            LinearGradient(
                                colors: [
                                    Color(red: 0.03, green: 0.05,
                                          blue: 0.16),
                                    Color(red: 0.05, green: 0.14,
                                          blue: 0.24),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing)
                            ForEach(0..<16, id: \.self) { index in
                                Circle()
                                    .fill(Color.white.opacity(
                                        0.35 + 0.55
                                        * abs(sin(Double(index)
                                                  * 1.7))))
                                    .frame(width: 2, height: 2)
                                    .offset(
                                        x: -150 + CGFloat(
                                            (index * 47) % 300),
                                        y: CGFloat(
                                            (index * 29) % 36)
                                            - 18)
                            }
                        } else {
                            YTColor.surface
                        }
                    }
                    .animation(.easeInOut(duration: 0.35),
                               value: spaceMode))
                .onChange(of: spaceMode) { _, value in
                    scheduleSpaceModeSwitch(to: value)
                }
                Picker(LK("テーマ"), selection: $themeMode) {
                    Text(verbatim: L("ダーク")).tag("dark")
                    Text("QLED").tag("qled")
                    Text(verbatim: L("ライト")).tag("light")
                    Text(verbatim: L("システム")).tag("system")
                }
                Picker(LK("デザイン"), selection: designSelection) {
                    Text("Liquid Glass").tag("liquid")
                    Text(verbatim: L("既存")).tag("classic")
                }
                if liquidGlass {
                    Picker(LK("Liquid Glass透明感"),
                           selection: $liquidGlassTransparency) {
                        Text(verbatim: L("標準（黒0.3）")).tag("standard")
                        Text(verbatim: L("黒0.15")).tag("black015")
                        Text(verbatim: L("黒0.1")).tag("black01")
                        Text(verbatim: L("tintなし")).tag("none")
                        Text("clear").tag("clear")
                    }
                }
            }
            Section(LK("起動")) {
                Toggle(isOn: $initialMusicTabIsLibrary) {
                    HStack(spacing: 2) {
                        Text(verbatim: L("初期タブをライブラリにする"))
                        SettingsInfoButton {
                            settingsInfo = SettingsInfo(
                                title: L("初期タブをライブラリにする"),
                                message: L("ONにすると、次回起動時にMusicの初期タブがライブラリになります。Musicホームの取得はホームタブを開くまで行いません。"))
                        }
                    }
                }
            }
            Section(LK("言語")) {
                Picker(LK("言語"), selection: $appLanguage) {
                    Text(verbatim: L("日本語")).tag("ja")
                    Text("English").tag("en")
                }
                Picker(LK("コメント翻訳言語"),
                       selection: $commentTranslationLanguage) {
                    Text(verbatim: L("日本語")).tag("ja")
                    Text(verbatim: L("英語")).tag("en")
                    Text(verbatim: L("韓国語")).tag("ko")
                    Text(verbatim: L("中国語（簡体字）")).tag("zh-CN")
                    Text(verbatim: L("中国語（繁体字）")).tag("zh-TW")
                    Text(verbatim: L("スペイン語")).tag("es")
                    Text(verbatim: L("フランス語")).tag("fr")
                    Text(verbatim: L("ドイツ語")).tag("de")
                    Text(verbatim: L("ポルトガル語")).tag("pt")
                    Text(verbatim: L("イタリア語")).tag("it")
                    Text(verbatim: L("ロシア語")).tag("ru")
                    Text(verbatim: L("インドネシア語")).tag("id")
                    Text(verbatim: L("タイ語")).tag("th")
                    Text(verbatim: L("ベトナム語")).tag("vi")
                    Text(verbatim: L("ヒンディー語")).tag("hi")
                    Text(verbatim: L("アラビア語")).tag("ar")
                }
                Toggle(LK("事前に翻訳"), isOn: $commentPretranslate)
            }
        }
    }



    // MARK: ダウンロード

    private var downloadSection: some View {
        Section {
            Toggle(LK("プレイリスト曲をキャッシュ"),
                   isOn: $musicCacheEnabled)
            .onChange(of: musicCacheEnabled) { _, enabled in
                if enabled {
                    MusicCacheStore.shared
                        .refreshArtworkIfNeeded()
                }
            }
        } header: {
            infoHeader(L("ダウンロード"), L("Musicのプレイリスト（いいねした曲を含む）内の曲は再生した時に音声とアートワーク（設定画質）を保存し、曲行「…」の「キャッシュに追加」ではプレイリスト外の曲も保存して、次回からキャッシュで再生する。上限・容量・削除は設定→ストレージ管理。"))
        }
    }


    // MARK: その他

    // 設定トップ（最初のページ）に出すストレージ管理への入口
    private var storageLink: some View {
        NavigationLink {
            StorageManagementView()
        } label: {
            HStack {
                Text(verbatim: L("ストレージ管理"))
                Spacer()
                Text(storageSizeText)
                    .foregroundColor(.gray)
            }
        }
        .task {
            // 実ファイル走査の合計（以前のHTTP＋メモリのみの
            // 集計はWebKit分等が漏れて過少だった）
            storageSizeText = Format.fileSize(
                await StorageScanner.totalSize())
        }
    }

    private var diagnosticsSection: some View {
        // クリア後の再描画を促す
        let _ = diagRevision
        return Section {
            Toggle("Metal HUD", isOn: $metalHUD)
            // 現在状態（抑制・クールダウン残り等は記録ではなく
            // 表示時点の値を出す）
            Text(verbatim: Diag.liveSnapshot())
                .font(.caption2.monospaced())
                .foregroundColor(.gray)
                .textSelection(.enabled)
            Button(L("診断を全部コピー")) {
                UIPasteboard.general.string = Diag.allText()
            }
            Button(L("診断をtxtでエクスポート")) {
                let url = FileManager.default
                    .temporaryDirectory
                    .appendingPathComponent("ytlite-diag.txt")
                try? Diag.allText().write(
                    to: url, atomically: true,
                    encoding: .utf8)
                diagExportURL = url
            }
            .sheet(isPresented: Binding(
                get: { diagExportURL != nil },
                set: { if !$0 { diagExportURL = nil } })) {
                if let diagExportURL {
                    ShareLink(item: diagExportURL) {
                        Text(verbatim: L("共有"))
                    }
                    .presentationDetents([.height(160)])
                }
            }
            Button(L("診断をクリア"), role: .destructive) {
                Diag.clearAll()
                InnerTubeData.clearDiagLines()
                playlistDebug = Settings.playlistDebug
                diagRevision += 1
            }
            // 全項目を常に出す。未記録は「未取得」と表示し、
            // 未実行・対象外・失敗を区別できるようにする。
            // 各値には記録時刻・版・認証形態が前置されている
            ForEach(Diag.entries, id: \.key) { entry in
                Text(verbatim: "\(entry.label): "
                    + Diag.value(entry.key))
                    .font(.caption2)
                    .foregroundColor(.gray)
                    .textSelection(.enabled)
            }
            // プレイリスト取得診断。デバイスコードログインで
            // 一覧が出ない場合の切り分け用に、ソースごとの
            // HTTP状態・応答サイズ・拾えた件数・renderer集計を
            // 出す（タイトル・IDは含めない）
            Button {
                playlistDebugLoading = true
                Task {
                    _ = await InnerTubeData().myPlaylists(
                        forceRefresh: true)
                    playlistDebug = Settings.playlistDebug
                    playlistDebugLoading = false
                }
            } label: {
                HStack {
                    Text(verbatim: L("プレイリスト取得診断"))
                    if playlistDebugLoading {
                        ProgressView()
                    }
                }
            }
            .disabled(playlistDebugLoading)
        } header: {
            infoHeader(L("診断"), L("通信量HUDは指で移動できる。端末全体の通信量のため他アプリ分も混ざるが、加算はアプリ表示中とPiP／バックグラウンド再生中だけ。"))
        }
    }

    private var otherSection: some View {
        Section(LK("その他")) {
            LabeledContent(LK("バージョン"), value: appVersion)
            Button {
                checkForUpdate()
            } label: {
                HStack {
                    Text(verbatim: L("更新を確認"))
                    Spacer()
                    if updateChecking {
                        ProgressView()
                    }
                }
            }
            .disabled(updateChecking)
            if let updateMessage {
                Text(verbatim: updateMessage)
                    .font(.caption)
                    .foregroundColor(.gray)
            }
            if updateAvailable {
                Button(L("リリースページを開く")) {
                    if let url = URL(string:
                        "https://github.com/386612/yt-lite-music/releases/tag/\(AppVariant.releaseTag)") {
                        openURL(url)
                    }
                }
            }
            Button {
                if let url = URL(string:
                    "https://github.com/386612/yt-lite-music") {
                    openURL(url)
                }
            } label: {
                HStack {
                    Text(verbatim: L("リポジトリ"))
                    Spacer()
                    Text(verbatim: "github.com/386612/yt-lite-music")
                        .font(.caption)
                        .foregroundColor(.gray)
                    Image(systemName: "arrow.up.right.square")
                        .font(.caption)
                        .foregroundColor(.gray)
                }
            }
            NavigationLink(L("ライセンス")) { SettingsLicensePage(sheet: self) }
            Text(verbatim: L("データ取得・再生ともInnerTube（非公式）を使う軽量クライアントです。YouTube / Google とは無関係の非公式アプリです。本体コードはMIT License、第三者データの出典はリポジトリのTHIRD_PARTY_NOTICES.mdを参照。"))
                .font(.caption)
                .foregroundColor(.gray)
        }
    }

    /// 固定リリースのapps.json（SideStore/AltStoreソースと
    /// 同じもの）を取り、ビルド番号（CIのrun_number）で
    /// 現在版と比較する。版形式は0.4.<run_number>なので
    /// ビルド番号の大小がそのまま新旧になる
    private func checkForUpdate() {
        guard !updateChecking else { return }
        updateChecking = true
        updateMessage = L("確認中…")
        updateAvailable = false
        Task { @MainActor in
            defer { updateChecking = false }
            guard let url = URL(string:
                "https://github.com/386612/yt-lite-music/releases/download/\(AppVariant.releaseTag)/apps.json")
            else {
                updateMessage = L("更新を確認できませんでした。")
                return
            }
            var request = AppNetwork.request(url: url)
            // 固定リリースの上書き公開を古いキャッシュで
            // 見逃さないよう、毎回取り直す
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 15
            guard let (data, response) = try? await
                    AppNetwork.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = (try? JSONSerialization
                    .jsonObject(with: data)) as? [String: Any],
                  let apps = json["apps"] as? [[String: Any]],
                  let app = apps.first,
                  let versions = app["versions"]
                    as? [[String: Any]],
                  let latest = versions.first,
                  let latestVersion = latest["version"] as? String
            else {
                updateMessage = L("更新を確認できませんでした。")
                return
            }
            let currentBuild = Int(Bundle.main
                .infoDictionary?["CFBundleVersion"]
                as? String ?? "")
            let latestBuild = Int(latest["buildVersion"]
                as? String ?? "")
            let isNewer: Bool
            if let currentBuild, let latestBuild {
                isNewer = latestBuild > currentBuild
            } else {
                // ビルド番号が読めない場合は版の数値比較
                let current = (Bundle.main
                    .infoDictionary?["CFBundleShortVersionString"]
                    as? String ?? "0")
                    .split(separator: ".").map { Int($0) ?? 0 }
                let newest = latestVersion
                    .split(separator: ".").map { Int($0) ?? 0 }
                let count = max(current.count, newest.count)
                let paddedCurrent = current
                    + Array(repeating: 0,
                            count: count - current.count)
                let paddedNewest = newest
                    + Array(repeating: 0,
                            count: count - newest.count)
                isNewer = paddedCurrent
                    .lexicographicallyPrecedes(paddedNewest)
            }
            updateAvailable = isNewer
            updateMessage = isNewer
                ? Lf("新しいバージョン %@ があります。",
                     "\(latestVersion)")
                : L("最新です。")
        }
    }

    fileprivate var licensePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: L("本体コード（MIT License）"))
                    .font(.headline)
                Text(verbatim: Self.mitLicenseText)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                Text(verbatim: L("第三者データ・出典"))
                    .font(.headline)
                Text(verbatim: L("歌詞・音楽・アートワーク等の権利は各権利者に帰属します。Music再生画面の「膜」はNCS4JS（androidprod、MIT License）の方式を移植したものです。Flow（GPL-3.0）は方式・定義値の参考のみで、コードは移植していません。YouTube / Googleとは無関係の非公式アプリです。"))
                    .font(.caption)
                    .textSelection(.enabled)
                Button(L("LICENSEをGitHubで開く")) {
                    if let url = URL(string:
                        "https://github.com/386612/yt-lite-music/blob/main/LICENSE") {
                        openURL(url)
                    }
                }
                Button(L("THIRD_PARTY_NOTICES.mdをGitHubで開く")) {
                    if let url = URL(string:
                        "https://github.com/386612/yt-lite-music/blob/main/THIRD_PARTY_NOTICES.md") {
                        openURL(url)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(YTColor.background)
        .navigationTitle(LK("ライセンス"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
    }

    private static let mitLicenseText = """
        MIT License

        Copyright (c) 2026 386612

        Permission is hereby granted, free of charge, to any person obtaining a copy
        of this software and associated documentation files (the "Software"), to deal
        in the Software without restriction, including without limitation the rights
        to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
        copies of the Software, and to permit persons to whom the Software is
        furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all
        copies or substantial portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
        IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
        FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
        LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
        OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
        SOFTWARE.

        Note: This license covers the source code in this repository only. It does
        not grant any rights to third-party data or content obtained through the
        app (for example song lyrics, music, artwork, or trademarks). See THIRD_PARTY_NOTICES.md.
        """

    // MARK: アカウント（Googleログイン、デバイスコード方式）

    private var tokenExpiryText: String {
        let remaining = Settings.oauthTokenExpiry
            .timeIntervalSinceNow
        if remaining <= 0 { return L("期限切れ（次回更新）") }
        let hours = Int(remaining / 3600)
        if hours >= 1 { return Lf("あと%@時間", "\(hours)") }
        return Lf("あと%@分", "\(max(1, Int(remaining / 60)))")
    }

    /// アカウント（案A）。1セクションに2方式を並べる。
    /// 最終的にはどちらのログインだけでも全部使える形にする
    @ViewBuilder
    private var accountSection: some View {
        Section {
            if oauthLoggedIn || cookieLoggedIn {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(YTColor.surface)
                        CachedImage(url: accountInfo?.avatarURL
                                        ?? URL(string: Settings.accountAvatarURL),
                                    maxPixelSize: 168, fadesIn: false)
                            .scaledToFill()
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(verbatim: accountInfo?.name ?? L("アカウント"))
                                .font(.headline)
                            if let handle = accountInfo?.handle {
                                Text(verbatim: handle)
                                    .font(.subheadline)
                                    .foregroundColor(.gray)
                            }
                        }
                        HStack(spacing: 5) {
                            PulsingDot()
                            Text(verbatim: L("ログイン済み"))
                        }
                        .font(.caption)
                        .foregroundColor(.green)
                    }
                }
                .padding(.vertical, 4)
            }
            // デバイスコード行
            if let deviceCode {
                Text(verbatim: Lf("ブラウザで %@ を開き、下のコードを入力してください。", "\(deviceCode.verificationURL)"))
                    .font(.caption)
                    .foregroundColor(.gray)
                Text(deviceCode.userCode)
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .textSelection(.enabled)
                Button(L("コードをコピー")) {
                    UIPasteboard.general.string = deviceCode.userCode
                }
                Button(L("ブラウザで開く")) {
                    if let url = URL(string: deviceCode.verificationURL) {
                        openURL(url)
                    }
                }
                HStack(spacing: 10) {
                    ProgressView()
                    Text(verbatim: L("入力を待っています…"))
                        .font(.caption)
                        .foregroundColor(.gray)
                }
                Button(L("キャンセル"), role: .destructive) {
                    loginTask?.cancel()
                    loginTask = nil
                    self.deviceCode = nil
                }
            } else {
                HStack {
                    Text(verbatim: L("デバイスコード"))
                    Spacer()
                    if oauthLoggedIn {
                        Button(L("ログアウト"),
                               role: .destructive) {
                            OAuth.logout()
                            if !Settings.isLoggedIn {
                                Settings.accountAvatarURL = ""
                            }
                            oauthLoggedIn = false
                            onChange()
                        }
                    } else {
                        Button(L("ログイン")) {
                            startDeviceLogin()
                        }
                    }
                }
                if oauthLoggedIn {
                    LabeledContent(LK("トークン期限"),
                                   value: tokenExpiryText)
                }
            }
            // Cookie行
            HStack {
                Text(verbatim: L("Cookie"))
                Spacer()
                if cookieLoggedIn {
                    Button(L("ログアウト"),
                           role: .destructive) {
                        CookieAuth.logout()
                        cookieLoggedIn = false
                        onChange()
                    }
                } else {
                    Button(L("ログイン")) {
                        showCookieLogin = true
                    }
                }
            }
            if cookieLoggedIn, let expiry = CookieAuth.expiryDate {
                LabeledContent(LK("Cookie期限"),
                               value: expiry.formatted(
                                date: .abbreviated,
                                time: .omitted))
            }
            if let loginError {
                Text(loginError)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        } header: {
            infoHeader(L("アカウント"), L("ログイン方法はデバイスコードとCookieの2つ。どちらか片方だけでも使えます。両方ログイン中はCookieを優先し、失敗したらデバイスコードへ切り替えます。再生はどちらでもゲスト取得のままです。"))
        }
    }

    private func startDeviceLogin() {
        loginError = nil
        loginTask = Task {
            do {
                let code = try await OAuth.requestDeviceCode()
                deviceCode = code
                try await OAuth.pollForToken(code)
                deviceCode = nil
                oauthLoggedIn = true
                onChange()
            } catch is CancellationError {
                deviceCode = nil
            } catch {
                deviceCode = nil
                if !Task.isCancelled {
                    // オフライン時は生のエラー文ではなく
                    // オフライン表示の文面にする
                    let urlCode = (error as? URLError)?.code
                    if Settings.offlineModeEnabled {
                        loginError = L("オフラインモードです")
                    } else if urlCode == .notConnectedToInternet
                        || urlCode == .dataNotAllowed
                        || urlCode == .internationalRoamingOff
                        || urlCode == .networkConnectionLost {
                        loginError = L("オフラインです")
                    } else {
                        loginError = (error as? LocalizedError)?
                            .errorDescription
                            ?? error.localizedDescription
                    }
                }
            }
            loginTask = nil
        }
    }
}


/// 設定の各ページ。遷移先に計算プロパティの
/// `some View`を直接渡すと、設定トップ表示時に
/// 全ページ分の型メタデータを一度に解決して
/// スタックが溢れる（0.4.987で実機クラッシュ）。
/// 具体的なstructで受けて型を構造体名1つに潰す。
/// 中身は従来ページそのままで、見た目・保存先は
/// 不変。sheetは値コピーだが、@State／@AppStorage
/// の保存場所は元のものを指すため、ページ内の
/// 切替・保存は従来通り親へ反映される。
private struct SettingsAccountPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.accountPage }
}

private struct SettingsPlaybackPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.playbackPage }
}

private struct SettingsDisplayPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.displayPage }
}


private struct SettingsMusicPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.musicPage }
}

private struct SettingsWidgetPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.widgetPage }
}

private struct SettingsOtherPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.otherPage }
}

private struct SettingsDiagnosticsPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.diagnosticsPage }
}

private struct SettingsLinkedPlaylistsPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.linkedPlaylistsPage }
}

private struct SettingsExperimentPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.experimentPage }
}

private struct SettingsNetworkPage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.networkPage }
}

private struct SettingsLicensePage: View {
    let sheet: SettingsSheetView
    var body: some View { sheet.licensePage }
}

/// 歌詞提供元の取得順・有効/無効。編集ボタンでドラッグ
/// 並び替え、トグルで有効/無効。変更は即保存され、
/// 取得済みの歌詞キャッシュは次に歌詞を開いた時に捨てて
/// 取り直す（MusicView側で設定の署名を見ている）
struct LyricsProviderSettingsView: View {
    @State private var showInfo = false
    @State private var infoProvider: LyricsProvider?
    @State private var providers = Settings.lyricsProviderOrder
    @State private var disabled = Settings.disabledLyricsProviders

    var body: some View {
        List {
            Section {
                ForEach(providers) { provider in
                    Toggle(isOn: enabledBinding(provider)) {
                        HStack(spacing: 2) {
                            VStack(alignment: .leading,
                                   spacing: 2) {
                                Text(provider.displayName)
                                    .foregroundColor(
                                        disabled.contains(provider)
                                            ? .gray
                                            : YTColor.primaryText)
                                Text(provider.detail)
                                    .font(.caption)
                                    .foregroundColor(.gray)
                            }
                            SettingsInfoButton {
                                infoProvider = provider
                            }
                        }
                    }
                }
                .onMove { source, destination in
                    providers.move(fromOffsets: source,
                                   toOffset: destination)
                    Settings.lyricsProviderOrder = providers
                }
            } header: {
                HStack(spacing: 2) {
                    Text(verbatim: L("歌詞の取得順"))
                    SettingsInfoButton { showInfo = true }
                }
            }
            Section {
                Button(L("デフォルトに戻す")) {
                    Settings.resetLyricsProviders()
                    providers = Settings.lyricsProviderOrder
                    disabled = Settings.disabledLyricsProviders
                }
            }
        }
        .scrollContentBackground(.hidden)
        .listRowBackground(YTColor.surface)
        .background(YTColor.background)
        .tint(YTColor.blue)
        .navigationTitle(LK("歌詞の取得順"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(YTColor.background, for: .navigationBar)
        .sheet(isPresented: $showInfo) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(verbatim: L("歌詞の取得順"))
                        .font(.headline)
                        .foregroundColor(YTColor.primaryText)
                    Spacer()
                    Button(L("閉じる")) { showInfo = false }
                        .font(.subheadline.weight(.semibold))
                }
                Text(verbatim: L("上から順に取得する。同期歌詞が見つかればプレーン（同期なし）より優先し、同種内では上の提供元を採用する。OFFの提供元は取得しない。"))
                    .font(.subheadline)
                    .foregroundColor(YTColor.secondaryText)
                Spacer()
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .presentationDetents([.medium])
            .ytSheetBackground()
        }
        .sheet(item: $infoProvider) { provider in
            LyricsProviderInfoSheet(provider: provider) {
                infoProvider = nil
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
                    .foregroundColor(YTColor.primaryText)
            }
        }
    }

    private func enabledBinding(
        _ provider: LyricsProvider) -> Binding<Bool> {
        Binding(
            get: { !disabled.contains(provider) },
            set: { enabled in
                if enabled {
                    disabled.remove(provider)
                } else {
                    disabled.insert(provider)
                }
                Settings.disabledLyricsProviders = disabled
            })
    }
}

/// Cookieログイン用Web画面。ログイン完了でyoutube.comへ
/// 戻ったらCookieを保存して閉じる。手動の完了ボタンも置く
private final class CookieLoginModel: ObservableObject {
    weak var webView: WKWebView?

    func finish(onDone: @escaping () -> Void) {
        guard let webView else { onDone(); return }
        webView.configuration.websiteDataStore
            .httpCookieStore.getAllCookies { cookies in
                if CookieAuth.save(from: cookies) {
                    onDone()
                } else if let url = URL(
                        string: "https://www.youtube.com/") {
                    // youtube.com側のCookie（LOGIN_INFO等）が
                    // まだ無い。開いて付けさせてから自動保存
                    webView.load(URLRequest(url: url))
                }
            }
    }
}

private struct CookieLoginView: View {
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = CookieLoginModel()

    var body: some View {
        NavigationStack {
            CookieLoginWebView(model: model,
                               onLoggedIn: onDone)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(LK("Cookieでログイン"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("キャンセル")) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("完了")) {
                            model.finish(onDone: onDone)
                        }
                    }
                }
        }
    }
}

private struct CookieLoginWebView: UIViewRepresentable {
    var model: CookieLoginModel
    var onLoggedIn: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoggedIn: onLoggedIn)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 非永続ストア。保存するのはCookieAuth側だけ
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero,
                             configuration: config)
        view.navigationDelegate = context.coordinator
        // Googleの埋め込みWebView拒否を避けるため
        // SafariのUAを名乗る
        // 旧実装と同じデスクトップUA（iPhone UAだと
        // youtube.com側のCookieが揃わないことがある）
        view.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
            + " AppleWebKit/605.1.15 (KHTML, like Gecko)"
            + " Version/17.4 Safari/605.1.15"
        model.webView = view
        if let url = URL(string:
            "https://www.youtube.com/signin"
            + "?action_handle_signin=true&app=desktop&hl=ja"
            + "&next=https%3A%2F%2Fwww.youtube.com%2F") {
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ view: WKWebView,
                      context: Context) {}

    final class Coordinator: NSObject,
        WKNavigationDelegate {
        var onLoggedIn: () -> Void
        private var finished = false

        init(onLoggedIn: @escaping () -> Void) {
            self.onLoggedIn = onLoggedIn
        }

        private var movedToYouTube = false

        func webView(_ webView: WKWebView,
                     didFinish navigation: WKNavigation!) {
            guard !finished else { return }
            let host = webView.url?.host ?? ""
            webView.configuration.websiteDataStore
                .httpCookieStore.getAllCookies { cookies in
                    if host.contains("youtube.com") {
                        guard CookieAuth.save(from: cookies)
                        else { return }
                        self.finished = true
                        self.onLoggedIn()
                    } else if !self.movedToYouTube,
                              cookies.contains(where: {
                                  $0.name == "SID"
                                      && !$0.value.isEmpty
                              }),
                              let url = URL(string:
                                  "https://www.youtube.com/") {
                        // Google側ログイン完了。youtube.comを
                        // 開いてLOGIN_INFO等を付けさせる
                        self.movedToYouTube = true
                        webView.load(URLRequest(url: url))
                    }
                }
        }
    }
}
