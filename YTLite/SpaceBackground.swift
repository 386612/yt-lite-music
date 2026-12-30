import SwiftUI
import simd
import Metal
import MetalKit
import QuartzCore
import UIKit

extension MTKView {
    /// Metal HUDの表示可否はレイヤー単位の設定。
    /// 膜と星空背景は重なり順・解像度・描画条件が
    /// 違うためレイヤーは分けたまま、設定の適用だけ
    /// ここに統一する。OFFではLC側でHUDが有効でも
    /// そのレイヤーには出さない
    func applyMetalHUD(enabled: Bool) {
        (layer as? CAMetalLayer)?.developerHUDProperties =
            ["mode": enabled ? "default" : "disabled"]
    }
}

/// スペースモードの共有シーン状態。星雲の色・音反応・
/// 流れ星をここで一元管理し、各タブと再生画面の
/// SpaceBackgroundView（複数枚のMTKView）が同じ宇宙を
/// 描く。状態更新はフレーム時刻でガードし、複数枚が
/// 同時に描いても1フレームに1回だけ進める。
/// 触るのはメインスレッドのみ（MTKViewのdrawと
/// SwiftUI側の色設定）
final class SpaceSceneState {
    static let shared = SpaceSceneState()

    /// 星雲の目標色（曲が変わるたびアートワーク代表色から
    /// 設定される）。表示色はdraw側で滑らかに寄せる
    // 既定色も実在の星雲寄り（酸素の青緑／水素の赤／
    // 深宇宙の青）。彩度は天体写真らしく控えめに
    private var targetA = SIMD3<Float>(0.07, 0.18, 0.28)
    private var targetB = SIMD3<Float>(0.28, 0.09, 0.07)
    private var targetC = SIMD3<Float>(0.015, 0.035, 0.10)
    private var displayedA = SIMD3<Float>(0.07, 0.18, 0.28)
    private var displayedB = SIMD3<Float>(0.28, 0.09, 0.07)
    private var displayedC = SIMD3<Float>(0.015, 0.035, 0.10)

    private var elapsed: Float = 0
    private var lastFrameTime: CFTimeInterval?
    private var lastUpdateStamp: CFTimeInterval = 0
    private var bassSmooth: Float = 0
    private var trebleSmooth: Float = 0
    private var bassAverage: Float = 0
    private var beatGlow: Float = 0
    private var lastBeatAt: CFTimeInterval = 0
    /// 太陽系シミュレーションのカメラ位置（AU）と
    /// ズーム（対数）。背景の視差に使う。シミュレーション
    /// 以外の画面（パネル・再生画面）でも最後の値を
    /// 保持し、同じ宇宙が続いて見えるようにする
    private var cameraOffset = SIMD2<Float>(0, 0)
    private var cameraZoomLog: Float = 0
    private var lastCameraChangeAt: CFTimeInterval = 0

    /// カメラ位置を反映する。値が動いている間は
    /// 無音時30fps間引きの対象から外す（飛行・ピンチ中
    /// に背景だけ半分のフレームレートにならないように）
    func setCamera(offsetAU: CGPoint, zoom: Double) {
        let offset = SIMD2<Float>(Float(offsetAU.x),
                                  Float(offsetAU.y))
        let zoomLog = Float(log(max(zoom, 0.01)))
        if simd_distance(offset, cameraOffset) > 0.0005
            || abs(zoomLog - cameraZoomLog) > 0.0005 {
            cameraOffset = offset
            cameraZoomLog = zoomLog
            lastCameraChangeAt = CACurrentMediaTime()
        }
    }

    private struct Meteor {
        var position: SIMD2<Float>
        var velocity: SIMD2<Float>
        var life: Float
    }
    private var meteors: [Meteor] = []

    private init() {}

    /// アートワーク代表色（MusicViewのextractArtworkPalette
    /// が返す6要素＝暗めの2色）を星雲の色へ変換する。
    /// 実写寄りのため彩度・明るさの持ち上げは控えめにし、
    /// 色相は実在の星雲の色（水素の赤・酸素の青緑・
    /// 反射星雲の青）へ緩やかに寄せる。曲の色味は
    /// 残るが、蛍光色にはならない。3色目は2色の混色を
    /// 青寄りに寄せた深宇宙の色。nil（曲なし・抽出前）は
    /// 既定の青緑／赤／青に戻す
    func setPalette(_ palette: [Double]?) {
        guard let palette, palette.count == 6 else {
            targetA = SIMD3(0.07, 0.18, 0.28)
            targetB = SIMD3(0.28, 0.09, 0.07)
            targetC = SIMD3(0.015, 0.035, 0.10)
            return
        }
        // 実在の星雲色のアンカー（Hα／OIII／反射星雲）
        let anchors: [SIMD3<Float>] = [
            SIMD3(0.72, 0.20, 0.14),
            SIMD3(0.12, 0.52, 0.50),
            SIMD3(0.20, 0.36, 0.82),
        ]
        func nebula(_ r: Double, _ g: Double, _ b: Double,
                    targetMax: Float) -> SIMD3<Float> {
            var color = SIMD3<Float>(Float(r), Float(g), Float(b))
            // 彩度は落とす（天体写真の星雲は思ったより
            // 淡く、明るい色の霧にはならない）
            let mean = (color.x + color.y + color.z) / 3
            color = SIMD3(mean, mean, mean)
                + (color - SIMD3(mean, mean, mean)) * 0.72
            let newMax = max(color.x, max(color.y, color.z))
            if newMax > 0.01 {
                color *= targetMax / newMax
            } else {
                // モノクロのアートワークは青灰の星雲にする
                color = SIMD3(0.22, 0.30, 0.46) * targetMax
            }
            // 最も近い星雲色へ55%寄せる（色相の
            // ファンタジー感を消し、曲の色味は残す）
            let length = simd_length(color)
            if length > 0.01 {
                let direction = color / length
                var best = anchors[0]
                var bestDot: Float = -1
                for anchor in anchors {
                    let dot = simd_dot(
                        direction,
                        anchor / simd_length(anchor))
                    if dot > bestDot {
                        bestDot = dot
                        best = anchor
                    }
                }
                color += (best * targetMax - color) * 0.55
            }
            return simd_clamp(color, SIMD3(0, 0, 0),
                              SIMD3(1, 1, 1))
        }
        targetA = nebula(palette[0], palette[1], palette[2],
                         targetMax: 0.40)
        targetB = nebula(palette[3], palette[4], palette[5],
                         targetMax: 0.34)
        // 2色が近すぎる時はBを色相方向へずらして単調さを避ける
        if simd_distance(targetA, targetB) < 0.25 {
            targetB = simd_clamp(
                SIMD3(targetA.z, targetA.x, targetA.y) * 0.9,
                SIMD3(0, 0, 0), SIMD3(1, 1, 1))
        }
        targetC = simd_clamp(
            (targetA + targetB) * 0.22
                + SIMD3<Float>(0.01, 0.03, 0.16),
            SIMD3(0, 0, 0), SIMD3(1, 1, 1))
    }

    struct Frame {
        var time: Float
        var bass: Float
        var treble: Float
        var beat: Float
        var colorA: SIMD3<Float>
        var colorB: SIMD3<Float>
        var colorC: SIMD3<Float>
        /// 流れ星（位置xy・速度方向xyを詰めたもの、最大4）
        var meteors: [SIMD4<Float>]
        /// カメラ位置（AU）とズーム対数（背景視差用）
        var cameraOffset: SIMD2<Float>
        var cameraZoomLog: Float
    }

    /// 1フレーム分の状態を進めて返す。同じ時刻で複数回
    /// 呼ばれても進めるのは最初だけ（タブと再生画面が
    /// 遷移中に同時に描くため）
    func advance(now: CFTimeInterval) -> Frame {
        if now != lastUpdateStamp {
            lastUpdateStamp = now
            let rawDt = lastFrameTime.map { Float(now - $0) }
                ?? Float(1.0 / 60.0)
            lastFrameTime = now
            let dt = min(max(rawDt, 0), 0.1)
            elapsed += dt

            // 音反応。解析が止まっている間はレベルが0へ
            // 畳まれるため、穏やかに漂うだけになる
            let levels = WaveformAnalyzer.shared
                .interpolatedLevels(at: Date())
            var bass: Float = 0
            var bassWeight: Float = 0
            for index in 0..<min(8, levels.count) {
                let weight = Float(8 - index)
                bass += levels[index] * weight
                bassWeight += weight
            }
            bass = bassWeight > 0 ? bass / bassWeight : 0
            var treble: Float = 0
            if levels.count > 40 {
                for index in 40..<levels.count {
                    treble += levels[index]
                }
                treble /= Float(levels.count - 40)
            }
            // 低音は立ち上がり速く・減衰ゆっくり（脈動）、
            // 高音は瞬き用に速く追従させる
            let bassRate: Float = bass > bassSmooth ? 18 : 5
            bassSmooth += (bass - bassSmooth)
                * (1 - exp(-dt * bassRate))
            trebleSmooth += (treble - trebleSmooth)
                * (1 - exp(-dt * 14))

            // ビート検出: 低音が移動平均を大きく上回って
            // 立ち上がったら流れ星を1つ出す
            bassAverage += (bass - bassAverage)
                * (1 - exp(-dt * 1.5))
            if bass > bassAverage * 1.45 + 0.10,
               bass > 0.28,
               now - lastBeatAt > 0.45 {
                lastBeatAt = now
                beatGlow = 1
                spawnMeteor()
            }
            beatGlow *= exp(-dt * 3.5)

            // 流れ星を進める（座標はアスペクト補正済みUV空間。
            // xは画面幅/高さ倍の範囲、yは-0.5〜0.5）
            for index in meteors.indices {
                meteors[index].position +=
                    meteors[index].velocity * dt
                meteors[index].life -= dt * 0.85
            }
            meteors.removeAll { $0.life <= 0 }

            // 色は曲替わりでゆっくり移す
            let blend = 1 - exp(-dt / 0.45)
            displayedA += (targetA - displayedA) * blend
            displayedB += (targetB - displayedB) * blend
            displayedC += (targetC - displayedC) * blend
        }
        var packed: [SIMD4<Float>] = []
        for meteor in meteors.prefix(4) {
            packed.append(SIMD4(meteor.position.x,
                                meteor.position.y,
                                meteor.velocity.x,
                                meteor.velocity.y))
        }
        while packed.count < 4 {
            packed.append(SIMD4(0, 0, 0, 0))
        }
        // lifeは速度の長さに畳んで渡す（シェーダー側で
        // 尾の濃さに使う）。速度そのものは正規化して使う
        for index in meteors.prefix(4).indices {
            let speed = simd_length(meteors[index].velocity)
            if speed > 0 {
                packed[index].z = meteors[index].velocity.x
                    / speed * max(meteors[index].life, 0)
                packed[index].w = meteors[index].velocity.y
                    / speed * max(meteors[index].life, 0)
            }
        }
        return Frame(time: elapsed, bass: bassSmooth,
                     treble: trebleSmooth, beat: beatGlow,
                     colorA: displayedA, colorB: displayedB,
                     colorC: displayedC, meteors: packed,
                     cameraOffset: cameraOffset,
                     cameraZoomLog: cameraZoomLog)
    }

    /// 音反応・流れ星・色遷移が落ち着いているか。
    /// 落ち着いている間は星の瞬きと星雲の漂いだけなので、
    /// 描画側で30fpsへ間引いてよい（見た目は変わらない）
    var isIdle: Bool {
        CACurrentMediaTime() - lastCameraChangeAt > 0.12
            && bassSmooth < 0.015 && trebleSmooth < 0.015
            && beatGlow < 0.01 && meteors.isEmpty
            && simd_distance(displayedA, targetA) < 0.01
            && simd_distance(displayedB, targetB) < 0.01
            && simd_distance(displayedC, targetC) < 0.01
    }

    private func spawnMeteor() {
        guard meteors.count < 4 else { return }
        // 上半分のランダムな位置から斜め下へ。方向は
        // 左右どちらか、角度は浅めに散らす
        let fromLeft = Bool.random()
        let x: Float = fromLeft
            ? Float.random(in: -0.55 ... 0.1)
            : Float.random(in: -0.1 ... 0.55)
        let y = Float.random(in: 0.12 ... 0.48)
        let speed = Float.random(in: 0.85 ... 1.35)
        let angle = Float.random(in: 0.45 ... 0.75)
        let vx = (fromLeft ? 1 : -1) * cos(angle) * speed
        let vy = -sin(angle) * speed
        meteors.append(Meteor(position: SIMD2(x, y),
                              velocity: SIMD2(vx, vy),
                              life: 1))
    }
}

/// スペースモードの全画面背景。手続き生成の星雲
/// （FBM＋ドメインワーピング）と3層の星、流れ星を
/// Metalフラグメントシェーダーで描く。素材画像を
/// 使わないため端末解像度でもボケない。
/// シェーダーコンパイルに失敗したら黒背景に落とす
struct SpaceBackgroundView: UIViewRepresentable {
    /// 描画するか（タブ選択・再生画面展開度・前面状態を
    /// 呼び出し側が合成して渡す）。falseでもMTKViewは
    /// 残し、draw側で即戻る（付け外しで再生成しない）
    var isActive: Bool
    /// 膜のfps設定を流用する
    var fps: Int = MembraneFPSLevel.high.rawValue
    /// drawのたびに読む可否判定。SwiftUIの再評価を
    /// 待たずにタブ切替・展開度へ追従するため
    var activeProvider: (() -> Bool)?
    /// Metal HUD表示（設定→その他）。膜レイヤーと
    /// 同じく、OFFではLC側でHUDが有効でもこの
    /// レイヤーには出さない
    @AppStorage(Settings.metalHUDEnabledKey)
    private var metalHUDEnabled = false

    func makeCoordinator() -> SpaceRenderer {
        SpaceRenderer()
    }

    func makeUIView(context: Context) -> UIView {
        guard let renderer = SpaceRenderer.sharedPipeline()
        else {
            let view = UIView()
            view.backgroundColor = .black
            view.isUserInteractionEnabled = false
            return view
        }
        let view = MTKView(frame: .zero, device: renderer.device)
        view.delegate = context.coordinator
        context.coordinator.pipeline = renderer
        context.coordinator.activeProvider = activeProvider
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.008, green: 0.008,
                                        blue: 0.03, alpha: 1)
        view.isOpaque = true
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = fps
        view.isPaused = !isActive
        // 描画解像度は画面の半分（画素数は1/4）。
        // 星雲は柔らかい絵で、星の芯はシェーダー側で
        // 細く硬くしてあるため、半分でもボケて
        // 見えない。全画面フラグメントの計算量が
        // 1/4になり、通常操作・シート表示の引っかかり
        // （GPU飽和）が大きく減る
        view.contentScaleFactor = UIScreen.main.scale * 0.5
        view.applyMetalHUD(enabled: metalHUDEnabled)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.activeProvider = activeProvider
        guard let metalView = view as? MTKView else { return }
        metalView.applyMetalHUD(enabled: metalHUDEnabled)
        let targetScale = (metalView.window?.screen.scale
                           ?? UIScreen.main.scale) * 0.5
        if abs(metalView.contentScaleFactor
               - targetScale) > 0.01 {
            metalView.contentScaleFactor = targetScale
        }
        if metalView.preferredFramesPerSecond != fps {
            metalView.preferredFramesPerSecond = fps
        }
        if metalView.isPaused == isActive {
            metalView.isPaused = !isActive
        }
    }
}

final class SpaceRenderer: NSObject, MTKViewDelegate {
    /// デバイス・キュー・パイプラインは全背景で共有する
    /// （タブ3枚＋再生画面＋詳細で最大5枚生きるため、
    /// シェーダーコンパイルを1回に抑える）
    struct Pipeline {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let state: MTLRenderPipelineState
    }
    private static var cachedPipeline: Pipeline?
    private static var pipelineFailed = false

    static func sharedPipeline() -> Pipeline? {
        if let cachedPipeline { return cachedPipeline }
        if pipelineFailed { return nil }
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(
                source: shaderSource, options: nil),
              let vertex = library.makeFunction(
                name: "spaceVertex"),
              let fragment = library.makeFunction(
                name: "spaceFragment")
        else {
            pipelineFailed = true
            return nil
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        guard let attachment = descriptor.colorAttachments[0]
        else {
            pipelineFailed = true
            return nil
        }
        attachment.pixelFormat = .bgra8Unorm
        guard let state = try? device.makeRenderPipelineState(
            descriptor: descriptor)
        else {
            pipelineFailed = true
            return nil
        }
        let pipeline = Pipeline(device: device, queue: queue,
                                state: state)
        cachedPipeline = pipeline
        return pipeline
    }

    var pipeline: Pipeline?
    var activeProvider: (() -> Bool)?
    /// 直前に描いた時刻（無音時の30fps間引き用）
    private var lastDrawTime: CFTimeInterval = 0

    /// uniformは全てfloat4で揃え、Swift側とMetal側の
    /// アライメントずれを避ける
    private struct Uniforms {
        var params0: SIMD4<Float>  // 解像度xy, 時間, 低音
        var params1: SIMD4<Float>  // 高音, ビート, カメラxy(AU)
        var params2: SIMD4<Float>  // ズーム対数, 予備, 予備, 予備
        var colorA: SIMD4<Float>
        var colorB: SIMD4<Float>
        var colorC: SIMD4<Float>
        var meteor0: SIMD4<Float>
        var meteor1: SIMD4<Float>
        var meteor2: SIMD4<Float>
        var meteor3: SIMD4<Float>
    }

    func mtkView(_ view: MTKView,
                 drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // 音反応が落ち着いている間（無音・一時停止・
        // 曲なし）は30fpsへ間引く。星の瞬きと星雲の
        // 漂いは緩やかなので見た目は変わらない。
        // 間引いた分は次フレームのdtに含まれるため
        // 時間の進みは連続する
        let now = CACurrentMediaTime()
        if SpaceSceneState.shared.isIdle,
           now - lastDrawTime < 1.0 / 30.0 - 0.002 {
            return
        }
        guard let pipeline,
              activeProvider?() ?? true,
              let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let commandBuffer = pipeline.queue
                .makeCommandBuffer(),
              let encoder = commandBuffer
                .makeRenderCommandEncoder(descriptor: descriptor)
        else { return }
        lastDrawTime = now
        let frame = SpaceSceneState.shared.advance(now: now)
        var uniforms = Uniforms(
            params0: SIMD4(Float(view.drawableSize.width),
                           Float(view.drawableSize.height),
                           frame.time, frame.bass),
            params1: SIMD4(frame.treble, frame.beat,
                           frame.cameraOffset.x,
                           frame.cameraOffset.y),
            params2: SIMD4(frame.cameraZoomLog, 0, 0, 0),
            colorA: SIMD4(frame.colorA, 1),
            colorB: SIMD4(frame.colorB, 1),
            colorC: SIMD4(frame.colorC, 1),
            meteor0: frame.meteors[0],
            meteor1: frame.meteors[1],
            meteor2: frame.meteors[2],
            meteor3: frame.meteors[3])
        encoder.setRenderPipelineState(pipeline.state)
        encoder.setFragmentBytes(
            &uniforms,
            length: MemoryLayout<Uniforms>.stride,
            index: 0)
        encoder.drawPrimitives(type: .triangle,
                               vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct SpaceUniforms {
        float4 params0; // 解像度xy, 時間, 低音
        float4 params1; // 高音, ビート, カメラxy(AU)
        float4 params2; // ズーム対数, 予備, 予備, 予備
        float4 colorA;
        float4 colorB;
        float4 colorC;
        float4 meteor0;
        float4 meteor1;
        float4 meteor2;
        float4 meteor3;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut spaceVertex(uint vertexID [[vertex_id]]) {
        VertexOut out;
        float2 pos = float2((vertexID << 1) & 2, vertexID & 2);
        out.uv = pos;
        out.position = float4(pos * 2.0 - 1.0, 0.0, 1.0);
        return out;
    }

    static float hash12(float2 p) {
        float3 p3 = fract(float3(p.xyx) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
    }

    static float2 hash22(float2 p) {
        float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.xx + p3.yz) * p3.zy);
    }

    static float valueNoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0 - 2.0 * f);
        float a = hash12(i);
        float b = hash12(i + float2(1.0, 0.0));
        float c = hash12(i + float2(0.0, 1.0));
        float d = hash12(i + float2(1.0, 1.0));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    // octavesは用途で絞る（ワープと暗黒帯は低周波だけ
    // で足り、密度と細部も最上位オクターブの寄与は
    // 振幅0.04と小さい）。平均値が5オクターブ時と
    // 揃うよう補正し、星雲の濃さの分布を変えない。
    // ノイズ評価は1ピクセルあたり25回→17回
    static float fbm(float2 p, int octaves) {
        float value = 0.0;
        float amplitude = 0.55;
        float2x2 rot = float2x2(0.80, 0.60, -0.60, 0.80);
        for (int i = 0; i < 5; i++) {
            if (i >= octaves) { break; }
            value += amplitude * valueNoise(p);
            p = rot * p * 2.03 + float2(11.3, 7.1);
            amplitude *= 0.52;
        }
        float meanCorrection = octaves == 3 ? 0.058
            : octaves == 4 ? 0.020 : 0.0;
        return value + meanCorrection;
    }

    // 星1層。格子ごとに1つ星を置き、距離で光らせる。
    // densityは天の川の帯での星密度（帯の外は間引く）。
    // 明るさ・色温度・瞬きは実写寄り: 暗い星が大多数で
    // 明るい星はごく少数、色はほぼ白で僅かに青白／暖色、
    // 大気のない宇宙なので瞬きはほぼ無し（音反応だけ
    // 控えめに残す）。回折スパイクは最輝星だけに細く弱く
    static float3 starLayer(float2 p, float scale, float time,
                            float treble, float seed,
                            bool spikes, float density) {
        float2 grid = p * scale;
        float2 cell = floor(grid);
        // 帯の外では星そのものを間引く
        if (hash12(cell + seed * 5.3) > density) {
            return float3(0.0);
        }
        float2 local = fract(grid) - 0.5;
        float h = hash12(cell + seed);
        float2 offset = (hash22(cell + seed * 1.7) - 0.5) * 0.72;
        float2 d = local - offset;
        float dist = length(d);
        // 星から遠いピクセルは光がほぼ0（ハローは
        // exp(-0.48*14)≈0.001）。回折スパイクのある
        // 明るい星だけは先端まで計算する
        if (dist > 0.30 && !(spikes && h > 0.985)) {
            return float3(0.0);
        }
        float twinkle = 0.94 + 0.06 * sin(time * (1.5 + h * 3.0)
                                          + h * 43.7);
        twinkle *= 1.0 + treble * 0.35;
        // 等級分布は急峻に（h^10）。淡い星の床は
        // ごく僅かにし、明るい星だけが際立つ。
        // 芯は半分解像度でもボケて見えないよう
        // 細く硬くし、ピークで明るさを補う。
        // ハローは実写の星像らしく弱く狭く
        float h2 = h * h;
        float h4 = h2 * h2;
        float magnitude = 0.015 + h4 * h4 * h2 * 1.7;
        float core = exp(-dist * dist * 2400.0) * 2.4;
        float halo = exp(-dist * 60.0) * 0.030;
        float light = (core + halo) * magnitude * twinkle;
        if (spikes && h > 0.985) {
            float spikeX = exp(-abs(d.y) * 460.0)
                * exp(-abs(d.x) * 18.0);
            float spikeY = exp(-abs(d.x) * 460.0)
                * exp(-abs(d.y) * 18.0);
            light += (spikeX + spikeY) * 0.16 * twinkle;
        }
        // 色温度: 大多数はほぼ白、青白と暖色は少数で
        // 彩度も控えめ（実在の星の見え方）
        float t = hash12(cell + seed * 3.1);
        float3 tint = float3(0.96, 0.97, 1.0);
        tint = mix(tint, float3(0.78, 0.86, 1.0),
                   smoothstep(0.78, 0.97, t));
        tint = mix(tint, float3(1.0, 0.85, 0.68),
                   1.0 - smoothstep(0.03, 0.22, t));
        return tint * light;
    }

    static float meteorLight(float2 p, float4 meteor) {
        float life = length(meteor.zw);
        if (life <= 0.001) { return 0.0; }
        float2 dir = meteor.zw / life;
        float2 head = meteor.xy;
        float2 tail = head - dir * 0.34;
        float2 pa = p - tail;
        float2 ba = head - tail;
        float t = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
        float dist = length(pa - ba * t);
        float headDist = length(p - head);
        // 軌跡から離れたピクセルは光がほぼ0
        if (dist > 0.12 && headDist > 0.12) {
            return 0.0;
        }
        float body = exp(-dist * 160.0) * t * t;
        float glow = exp(-dist * 26.0) * t * 0.35;
        float headLight = exp(-headDist * 90.0) * 1.4;
        return (body + glow + headLight) * life;
    }

    fragment float4 spaceFragment(
        VertexOut in [[stage_in]],
        constant SpaceUniforms &u [[buffer(0)]]) {
        float2 resolution = u.params0.xy;
        float time = u.params0.z;
        float bass = u.params0.w;
        float treble = u.params1.x;
        float beat = u.params1.y;
        float2 camera = u.params1.zw;
        float zoomLog = u.params2.x;
        float aspect = resolution.x / max(resolution.y, 1.0);
        float2 uv = in.uv;
        // yは上向き正のアスペクト補正座標（中心原点）
        float2 p = float2((uv.x - 0.5) * aspect, 0.5 - uv.y);

        // 低音で星雲がわずかに膨らむ。カメラ移動では
        // 星雲は遠景として僅かにだけずれ、ズームでも
        // ほとんど拡大しない（無限遠の背景のため）
        float2 nebulaP = p * (2.05 - bass * 0.10)
            * exp(zoomLog * 0.05)
            + float2(camera.x, -camera.y) * 0.012;
        float drift = time * 0.008;
        float2 warp = float2(
            fbm(nebulaP + float2(drift, 0.0), 3),
            fbm(nebulaP + float2(5.2, 1.3) - drift, 3));
        float density = fbm(nebulaP + warp * 2.1
                            + float2(-drift * 1.4, drift), 4);
        float detail = fbm(nebulaP * 2.6 - warp * 1.6
                           + float2(3.7, 9.2) + drift * 2.0, 4);
        float clouds = smoothstep(0.42, 0.95, density);
        float wisps = smoothstep(0.52, 0.97, detail);

        // 天の川の帯。斜めに横切る星密度の勾配で、
        // 帯の中は未分解の星の淡い光と星の密集、
        // 外は疎らになる。ワープで帯を緩やかに曲げる
        // （追加のノイズ評価なし）
        float bandCoord = dot(p, float2(0.80, -0.60))
            + (warp.x - 0.5) * 0.45 + 0.12;
        float band = exp(-bandCoord * bandCoord * 5.0);

        // 星雲は暗い宇宙に薄く漂う程度に（実写の
        // 星雲は背景の大半が黒）。芯の発光も控えめに
        float3 color = float3(0.004, 0.005, 0.012);
        color += u.colorC.rgb * clouds * 0.12;
        color += u.colorA.rgb * clouds * clouds * 0.18;
        color += u.colorB.rgb * wisps * wisps * wisps
            * clouds * 0.22;
        float coreGlow = clouds * wisps;
        color += (u.colorA.rgb + u.colorB.rgb) * 0.5
            * coreGlow * coreGlow * coreGlow * 0.24;
        // 帯の中の未分解の星明かり（青白く淡い）
        color += float3(0.55, 0.62, 0.78) * band
            * (0.008 + wisps * 0.018);
        // 暗黒星雲のダストレーーン。星雲だけでなく
        // 背後の星も遮る（実写の暗黒帯の見え方）
        float dust = fbm(nebulaP * 1.8 + warp * 2.6
                         + float2(8.4, 2.9), 3);
        float dustShade = smoothstep(0.48, 0.82, dust);
        color *= 1.0 - dustShade * 0.62;
        // 低音の脈動とビートの閃光（控えめに）
        color *= 1.0 + bass * 0.12 + beat * 0.04;

        // 星（奥行き3層、ゆっくり流れる視差）。
        // 帯の中ほど密に、ダストレーーンの背後では
        // 暗くなる
        float2 flow = float2(time * 0.004, -time * 0.0016);
        float starShade = 1.0 - dustShade * 0.75;
        float3 stars = float3(0.0);
        // 奥行き3層の視差。手前の層ほどカメラ移動で
        // 大きくずれ、ズームでも広がる。カメラyは
        // 軌道面の傾き（縦圧縮）に合わせて弱める
        float2 camShift = float2(camera.x, -camera.y * 0.62);
        stars += starLayer(p * exp(zoomLog * 0.05)
                           + flow * 0.4 + camShift * 0.020,
                           26.0, time,
                           treble, 3.1, false,
                           0.38 + band * 0.62) * 0.42;
        stars += starLayer(p * exp(zoomLog * 0.09)
                           + flow * 0.8 + camShift * 0.045,
                           15.0, time,
                           treble, 7.7, false,
                           0.55 + band * 0.45) * 0.68;
        stars += starLayer(p * exp(zoomLog * 0.14)
                           + flow * 1.5 + camShift * 0.085,
                           8.0, time,
                           treble, 13.3, true,
                           0.80 + band * 0.20) * 0.95;
        color += stars * starShade;

        // 流れ星
        float meteor = meteorLight(p, u.meteor0)
            + meteorLight(p, u.meteor1)
            + meteorLight(p, u.meteor2)
            + meteorLight(p, u.meteor3);
        color += float3(0.92, 0.95, 1.0) * meteor * 0.85;

        // 周辺減光とトーンマップ
        float vignette = 1.0 - dot(p, p) * 0.42;
        color *= clamp(vignette, 0.45, 1.0);
        // 黒を締めたまま明部だけ圧縮する
        color = 1.0 - exp(-color * 1.35);
        // バンディング防止のディザ
        color += (hash12(in.position.xy) - 0.5) / 255.0;
        return float4(color, 1.0);
    }
    """
}

/// 惑星化したアートワークへ重ねる球面シェーディング。
/// 光源方向は呼び出し側が渡す（太陽系では中心の太陽
/// 方向、単体表示では左上）。ターミネーター（昼夜
/// 境界）は光源と反対側に付き、夜側はほぼ真っ暗に
/// 地球照程度の微光だけ残す。大気のリムは薄く、
/// 昼側だけに付く。円形に切り抜かれたアートワークの
/// 上に重ねて使う。グラデーションの半径は実寸に
/// 合わせる（固定半径だと小さい惑星で夜側が
/// 落ちきらず平面的に見える）
struct SpacePlanetShade: View {
    var glowColor: Color
    /// 光源への方向（画面座標、正規化前でよい）
    var lightDirection = CGVector(dx: -0.7, dy: -0.7)

    private var light: CGVector {
        let length = max(hypot(lightDirection.dx,
                               lightDirection.dy), 0.001)
        return CGVector(dx: lightDirection.dx / length,
                        dy: lightDirection.dy / length)
    }

    /// 光源側の端点（UnitPoint）
    private var lightPoint: UnitPoint {
        UnitPoint(x: 0.5 + light.dx * 0.5,
                  y: 0.5 + light.dy * 0.5)
    }

    /// 夜側の端点（UnitPoint）
    private var nightPoint: UnitPoint {
        UnitPoint(x: 0.5 - light.dx * 0.5,
                  y: 0.5 - light.dy * 0.5)
    }

    var body: some View {
        GeometryReader { geo in
            let diameter: CGFloat = max(
                min(geo.size.width, geo.size.height), 1)
            ZStack {
                // 明暗境界（光源側=昼、反対側=夜）。
                // 昼側の持ち上げは僅かに、夜側は深く落とす
                Ellipse()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: .white.opacity(0.08),
                                  location: 0),
                            .init(color: .clear,
                                  location: 0.34),
                            .init(color: .black.opacity(0.28),
                                  location: 0.62),
                            .init(color: .black.opacity(0.68),
                                  location: 0.84),
                            .init(color: .black.opacity(0.90),
                                  location: 1),
                        ],
                        center: UnitPoint(
                            x: 0.5 + light.dx * 0.34,
                            y: 0.5 + light.dy * 0.34),
                        startRadius: 0,
                        endRadius: diameter * 0.88))
                // 夜側の地球照（星雲色のごく弱い反射）
                Ellipse()
                    .fill(LinearGradient(
                        colors: [.clear,
                                 glowColor.opacity(0.06)],
                        startPoint: lightPoint,
                        endPoint: nightPoint))
                // 大気のリムライト。blurの代わりに太く薄い
                // 線と細く濃い線の二重描きで柔らかさを出す
                // （オフスクリーン描画を避ける）
                Ellipse()
                    .stroke(LinearGradient(
                        colors: [glowColor.opacity(0.16),
                                 glowColor.opacity(0.04),
                                 Color.clear],
                        startPoint: lightPoint,
                        endPoint: nightPoint),
                            lineWidth: 2.5)
                Ellipse()
                    .stroke(LinearGradient(
                        colors: [glowColor.opacity(0.50),
                                 glowColor.opacity(0.12),
                                 Color.clear],
                        startPoint: lightPoint,
                        endPoint: nightPoint),
                            lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
    }
}

/// 惑星の外側グロー。以前は単色円＋大きなblurで
/// 作っていたが、blurはオフスクリーン描画を伴い、
/// 浮遊・脈動で動くたび再計算されうる。放射
/// グラデーションなら通常の塗りだけで同じ柔らかい
/// にじみになる（惑星の外側だけが見える前提で
/// 減衰を合わせている）
struct SpacePlanetGlow: View {
    var color: Color
    var opacity: Double
    /// グロー全体の直径（惑星直径の約2倍で使う）
    var diameter: CGFloat

    var body: some View {
        Circle()
            .fill(RadialGradient(
                stops: [
                    .init(color: color.opacity(opacity),
                          location: 0),
                    .init(color: color.opacity(opacity * 0.32),
                          location: 0.42),
                    .init(color: color.opacity(opacity * 0.07),
                          location: 0.72),
                    .init(color: .clear, location: 1),
                ],
                center: .center,
                startRadius: 0,
                endRadius: diameter / 2))
            .frame(width: diameter, height: diameter)
            .allowsHitTesting(false)
    }
}

/// 低音で惑星が微かに拡縮するモディファイア。
/// 展開しきった再生画面でのみ有効にし、30fpsで
/// アナライザの補間値を読む
struct SpacePlanetPulseModifier: ViewModifier {
    var enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            TimelineView(
                .animation(minimumInterval: 1.0 / 30.0)
            ) { timeline in
                let levels = WaveformAnalyzer.shared
                    .interpolatedLevels(at: timeline.date)
                let bass = levels.prefix(8).reduce(0, +)
                    / Float(max(min(levels.count, 8), 1))
                content.scaleEffect(
                    1 + CGFloat(bass) * 0.022)
            }
        } else {
            content
        }
    }
}
