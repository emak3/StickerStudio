import MetalKit
import SwiftUI

/// シールを立体で描き、指に合わせて、めくる、運ぶ、貼る。
///
/// 形は `PeelCurl` で計算し、Metalには頂点だけを渡す。
struct PeelSurface: UIViewRepresentable {
    let sticker: PeelSticker
    let layout: PeelLayout
    /// 開いているところの、スタンプの番号。
    let place: Int
    /// 机を進めた分。
    let scrolled: CGFloat
    /// パックの中の、今の場所。
    let startSlot: Int
    /// 編集していたときの、画像の場所。
    let origin: CGRect
    /// 変わるたびに、指の代わりに自動で貼る。
    let autoplay: Int
    let onEvent: (PeelView.Event) -> Void

    func makeUIView(context: Context) -> PeelView { PeelView(sticker: sticker, origin: origin, startSlot: startSlot) }
    func updateUIView(_ view: PeelView, context: Context) {
        (view.layout, view.place, view.scrolled, view.onEvent) = (layout, place, scrolled, onEvent)
        if autoplay > 0 { view.autoplay() }
    }
    static func dismantleUIView(_ view: PeelView, coordinator: ()) { view.isPaused = true }
}

/// はがす絵。まわりに、影のための余白を付けてある。
struct PeelSticker {
    static let padding = 0.14
    let image: CGImage
    let mask: MaskImage
    /// 元の画像の中で、絵がある範囲。
    let box: CGRect
    private let aspect: Double

    init?(_ picture: CGImage) {
        guard let box = try? Raster(picture, width: picture.width, height: picture.height).alphaMask.box, let cut = try? picture.dieCut() else { return nil }
        let long = Double(max(cut.width, cut.height)), pad = (long * Self.padding).rounded()
        guard let raster = try? Raster(size: CGSize(width: Double(cut.width) + pad * 2, height: Double(cut.height) + pad * 2), draw: { $0.drawUpright(cut, in: CGRect(x: pad, y: pad, width: Double(cut.width), height: Double(cut.height))) }),
              let image = try? raster.cgImage() else { return nil }
        (self.image, mask, self.box, aspect) = (image, raster.alphaMask, box, Double(picture.width) / Double(picture.height))
    }

    /// 長いほうを1としたときの、絵の幅。
    var wide: Double { box.width * aspect / max(box.width * aspect, box.height) }

    /// 絵が `side` に収まる大きさ。余白を含む。
    func size(fitting side: CGFloat) -> CGSize {
        let long = CGFloat(max(image.width, image.height)) / (1 + Self.padding * 2)
        return CGSize(width: CGFloat(image.width) * side / long, height: CGFloat(image.height) * side / long)
    }
}

final class PeelView: MTKView, MTKViewDelegate, UIGestureRecognizerDelegate {
    enum Event: Equatable { case touched, settled, lifted, hovering(Int), turning(Int), dropped, placed, finished }
    private enum Phase { case resting, peeling, held, landing, placed }

    private struct Vertex { var position: SIMD2<Float>; var uv: SIMD2<Float>; var normal: SIMD3<Float>; var height: Float }

    var layout: PeelLayout?
    var place = 0, scrolled: CGFloat = 0
    var onEvent: (Event) -> Void = { _ in }

    private let sticker: PeelSticker
    private let origin: CGRect
    private var pipeline: (body: any MTLRenderPipelineState, shadow: any MTLRenderPipelineState)?
    private var texture: (any MTLTexture)?
    private var queue: (any MTLCommandQueue)?
    private var indices: (any MTLBuffer)?
    private static let steps = 48

    private var phase = Phase.resting
    /// 途中で離して、貼り付き直しているところか。
    private var isReturning = false
    private var clock = CACurrentMediaTime(), age = 0.0
    private var body = CGSize.zero, outline: PeelOutline?
    // はがしている間。
    private var grab = SIMD2<Double>.zero, pull = SIMD2<Double>.zero, pullGoal = SIMD2<Double>.zero, pullStart = SIMD2<Double>.zero
    private var finger = SIMD2<Double>.zero, touchStart = SIMD2<Double>.zero
    private var lastTick = 0.0
    // 持っている間。
    private var hold = 0.0, middle = SIMD2<Double>.zero, velocity = SIMD2<Double>.zero, scale = 1.0, lean = 0.0
    private var slot = 0, heldAge = 0.0, edgeAge = 0.0, landingAge = 0.0, touchedDown = false
    private var auto: (age: Double, start: SIMD2<Double>)?
    private let light = UIImpactFeedbackGenerator(style: .light), firm = UIImpactFeedbackGenerator(style: .rigid), press = UIImpactFeedbackGenerator(style: .heavy)

    init(sticker: PeelSticker, origin: CGRect, startSlot: Int) {
        (self.sticker, self.origin, slot) = (sticker, origin, startSlot)
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        (isOpaque, backgroundColor, clearColor) = (false, .clear, MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0))
        (colorPixelFormat, sampleCount, preferredFramesPerSecond) = (.bgra8Unorm, 4, 120)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(touched))
        (press.minimumPressDuration, press.allowableMovement, press.delegate) = (0, .infinity, self)
        addGestureRecognizer(press)
        delegate = self
        prepare()
    }

    required init(coder: NSCoder) { fatalError() }

    // MARK: 指

    /// シートの上だけで指を受ける。ほかの場所では、机のスクロールと手帳のめくりに任せる。
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { auto == nil && phase == .resting && layout?.paper.contains(point) == true }

    /// シートに触れたら、机のスクロールより先に始める。
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { true }

    @objc private func touched(_ press: UILongPressGestureRecognizer) {
        let point = press.location(in: self), finger = SIMD2<Double>(point.x, point.y)
        switch press.state {
        case .began:
            guard auto == nil, phase == .resting else { return }
            begin(finger)
            onEvent(.touched)
        case .changed: if auto == nil { move(finger) }
        case .ended, .cancelled, .failed: if auto == nil { release() }
        default: break
        }
    }

    private func begin(_ point: SIMD2<Double>) {
        (phase, finger, touchStart, pullStart, isReturning) = (.peeling, point, point, pull, false)
        light.prepare()
    }

    private func move(_ point: SIMD2<Double>) {
        finger = point
        guard phase == .peeling, let outline else { return }
        let drag = point - touchStart
        // 待っている間にめくれている角と逆へ引いたときは、引いた向きの反対の端からはがす。
        if simd_length(drag) > 8, simd_length(pull) < 60, simd_dot(simd_normalize(drag), simd_normalize(pull + SIMD2(0, 0.001))) < 0.1 {
            let direction = simd_normalize(drag)
            (grab, pullStart, pull, touchStart) = (outline.start(direction), direction * 4, direction * 4, point)
        }
        pullGoal = pullStart + (point - touchStart)
    }

    private func release() {
        switch phase {
        case .peeling: (phase, pullGoal, isReturning) = (.resting, .zero, true); onEvent(.settled) // 離すと、元のように貼り付く。
        case .held:
            (phase, landingAge) = (.landing, 0)
            onEvent(.dropped)
        default: break
        }
    }

    /// 指の代わりに、はがして貼るまでを続けて見せる。
    func autoplay() {
        guard auto == nil, phase == .resting, let layout else { return }
        let start = SIMD2(layout.paper.midX, layout.paper.midY) + grab
        auto = (0, start)
        begin(start)
    }

    // MARK: 動き

    private func approach(_ value: Double, _ goal: Double, _ interval: Double, _ time: Double) -> Double { value + (goal - value) * (1 - exp(-interval / time)) }
    private func approach(_ value: SIMD2<Double>, _ goal: SIMD2<Double>, _ interval: Double, _ time: Double) -> SIMD2<Double> { value + (goal - value) * (1 - exp(-interval / time)) }

    private func step(_ interval: Double, _ layout: PeelLayout, _ outline: PeelOutline) {
        age += interval
        let home = SIMD2<Double>(layout.paper.midX, layout.paper.midY)
        if var playing = auto, phase == .peeling || phase == .held {
            playing.age += interval
            auto = playing
            let t = min(1, playing.age / 1.2), eased = t * t * (3 - 2 * t), goal = cell(slot, layout)
            move(playing.start + (SIMD2(goal.midX, goal.midY) - playing.start) * eased)
            if t >= 1 { release() }
        }
        switch phase {
        case .resting:
            // 角が少しめくれて、つまめることが分かる。
            let idle = SIMD2<Double>(-0.62, 0.78) * (age < 0.55 ? 0 : 40 + 9 * sin((age - 0.55) * 2.4))
            if age < 0.05, simd_length(pull) < 1 { grab = outline.start(simd_normalize(SIMD2(-0.62, 0.78))) }
            if isReturning { // 引いた端から貼り付ききったあとで、いつもの角をめくる。
                pull = approach(pull, .zero, interval, 0.07)
                if simd_length(pull) < 1 { (isReturning, age, pull) = (false, 0, .zero) }
            } else { pull = approach(pull, idle, interval, 0.12) }
            middle = approach(middle, home, interval, 0.09)
            scale = approach(scale, 1, interval, 0.09)
        case .peeling:
            pull = approach(pull, pullGoal, interval, 0.028)
            middle = approach(middle, home, interval, 0.09)
            scale = approach(scale, 1, interval, 0.09)
            let curl = PeelCurl(grab: grab, pulledBy: pull)
            if abs(curl.contact - lastTick) > 11 { // のりが少しずつはがれる手応え。
                light.tap(min(0.85, 0.35 + simd_length(pullGoal - pull) / 90))
                lastTick = curl.contact
            }
            if curl.contact > outline.reach(from: grab, curl.direction) * 0.6 {
                (phase, hold, velocity, heldAge, edgeAge) = (.held, 0, .zero, 0, 0)
                firm.tap()
                press.prepare()
                onEvent(.lifted)
            }
        case .held:
            hold = approach(hold, 1, interval, 0.075)
            pull = approach(pull, pullGoal, interval, 0.028)
            heldAge += interval
            // 手帳が上がりきるまでは、場所を選ばない。
            let point = CGPoint(x: finger.x, y: finger.y - scrolled), turned = auto == nil && heldAge > 0.45 ? layout.turn(at: point, from: place) : nil
            let over = heldAge > 0.45 && turned == nil ? layout.cell(at: point, in: layout.visible(at: place)) : nil
            // 端で少し待つと、めくれる。続けて待つと、もう1枚めくれる。
            edgeAge = turned == nil ? 0 : edgeAge + interval
            if let turned, edgeAge > 0.5 { edgeAge = -0.6; onEvent(.turning(turned)) }
            // 自動のときは、通り道のマスに入らず、自分の場所へ貼る。
            if auto == nil, let over, over != slot { slot = over; light.tap(0.5); onEvent(.hovering(over)) }
            follow(finger - grab * scale * 0.3, interval, 0.05)
            scale = approach(scale, over == nil ? 0.78 : fitted(layout) * 1.35, interval, 0.11)
            lean = approach(lean, min(0.35, max(-0.35, velocity.x * 0.00045)), interval, 0.08)
        case .landing, .placed:
            landingAge += interval
            hold = approach(hold, 1, interval, 0.075)
            let cell = cell(slot, layout)
            follow(SIMD2(cell.midX, cell.midY), interval, 0.055)
            scale = approach(scale, fitted(layout), interval, 0.07)
            lean = approach(lean, 0, interval, 0.06)
            if landingAge > 0.4, !touchedDown { touchedDown = true; phase = .placed; press.tap(); onEvent(.placed) }
            if landingAge > 1.05 { isPaused = true; onEvent(.finished) }
        }
    }

    private func follow(_ goal: SIMD2<Double>, _ interval: Double, _ time: Double) {
        let next = approach(middle, goal, interval, time)
        velocity = approach(velocity, (next - middle) / max(interval, 0.001), interval, 0.05)
        middle = next
    }

    /// 貼る場所。持ったあとの手帳は、画面に対して決まった場所にある。
    private func cell(_ slot: Int, _ layout: PeelLayout) -> CGRect { layout.cells[min(slot, layout.cells.count - 1)].offsetBy(dx: 0, dy: scrolled) }

    /// パックの1マスに収まる倍率。
    private func fitted(_ layout: PeelLayout) -> Double { layout.album.cell / (max(body.width, body.height) / (1 + PeelSticker.padding * 2)) }

    /// 今の形。台紙に貼り付いている形と、手に持った形を、はがれる瞬間につなぐ。
    private func vertices(_ layout: PeelLayout, _ outline: PeelOutline) -> [Vertex] {
        let home = phase == .held || phase == .landing || phase == .placed ? SIMD2<Double>(layout.paper.midX, layout.paper.midY) : middle
        let size = SIMD2<Double>(bounds.width, bounds.height), curl = PeelCurl(grab: grab, pulledBy: pull), steps = Self.steps, still = hold == 0
        // 貼るときは、下の端から順に押さえていく。
        let lay = min(1, max(0, landingAge / 0.4)), down = SIMD2<Double>(0.25, 0.97), tip = outline.start(down)
        let press = PeelCurl(grab: tip, direction: down, contact: outline.reach(from: tip, down) * (landingAge > 0 ? sin(min(1, lay * 1.0) * .pi) * 0.75 : 0), radius: 90, angle: 0.75)
        let speed = simd_length(velocity), way = speed > 1 ? velocity / speed : SIMD2(0, 1), bend = min(0.0016, speed * 0.0000016) * (1 - lay)
        let (c, s) = (cos(lean), sin(lean)), raised = 64 * hold * (1 - lay * lay)
        let eye = still ? home + grab + pull : middle
        var result: [Vertex] = []
        result.reserveCapacity((steps + 1) * (steps + 1))
        for row in 0...steps {
            for column in 0...steps {
                let uv = SIMD2(Double(column), Double(row)) / Double(steps), p = (uv - 0.5) * SIMD2(body.width, body.height)
                var position = SIMD3<Double>.zero, normal = SIMD3<Double>(0, 0, 1)
                if hold < 0.999 {
                    let a = curl.point(p)
                    position = SIMD3(home.x + a.position.x * (still ? scale : 1), home.y + a.position.y * (still ? scale : 1), a.position.z)
                    normal = a.normal
                }
                if !still {
                    let laid = press.point(p), q = simd_dot(p, way), local = SIMD2(laid.position.x, laid.position.y) * scale, slope = 2 * bend * q
                    let held = SIMD3(middle.x + local.x * c - local.y * s, middle.y + local.x * s + local.y * c, laid.position.z * scale + raised + bend * q * q)
                    let mix = hold < 0.999 ? hold : 1
                    position += (held - position) * mix
                    normal = simd_normalize(normal + (laid.normal + SIMD3(way * -slope, 0) - normal) * mix + SIMD3(0, 0, 0.0001))
                }
                // 指の真上から見た遠近を付ける。指とつまんだ点がずれない。
                let near = 900 / (900 - min(500, position.z)), flat = eye + (SIMD2(position.x, position.y) - eye) * near
                result.append(Vertex(position: SIMD2(Float(flat.x / size.x * 2 - 1), Float(1 - flat.y / size.y * 2)), uv: SIMD2(Float(uv.x), Float(uv.y)), normal: SIMD3<Float>(normal), height: Float(position.z)))
            }
        }
        return result
    }

    // MARK: 描画

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime(), interval = min(1 / 30.0, now - clock)
        clock = now
        guard let layout, bounds.width > 0 else { return }
        // 描けないときは、待たせずに終える。
        guard let pipeline, let texture, let indices, let queue else { isPaused = true; onEvent(.finished); return }
        let size = sticker.size(fitting: layout.paper.width * 0.8)
        if size != body {
            if outline == nil { // 編集していた場所と大きさから始める。
                let box = sticker.box, visible = layout.paper.width * 0.8 * sticker.wide
                middle = SIMD2(origin.minX + box.midX * origin.width, origin.minY + box.midY * origin.height)
                scale = box.width * origin.width / visible
            }
            (body, outline) = (size, PeelOutline(sticker.mask, size: size))
        }
        guard let outline else { return }
        step(interval, layout, outline)
        let points = vertices(layout, outline)
        guard let buffer = device?.makeBuffer(bytes: points, length: MemoryLayout<Vertex>.stride * points.count),
              let pass = currentRenderPassDescriptor, let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        var screen = SIMD2<Float>(Float(bounds.width), Float(bounds.height))
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&screen, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setRenderPipelineState(pipeline.shadow)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: indices.length / 2, indexType: .uint16, indexBuffer: indices, indexBufferOffset: 0)
        encoder.setRenderPipelineState(pipeline.body)
        // 貼り付いている側を先に、めくれて裏返った側をあとに描く。
        for side in [Float(1), -1] {
            var side = side
            encoder.setFragmentBytes(&side, length: 4, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: indices.length / 2, indexType: .uint16, indexBuffer: indices, indexBufferOffset: 0)
        }
        encoder.endEncoding()
        if let drawable = currentDrawable { commands.present(drawable) }
        commands.commit()
    }

    /// 組み立てには時間がかかるので、1度だけにする。
    private static var library: (any MTLLibrary)?

    private func prepare() {
        guard let device, let library = Self.library ?? (try? device.makeLibrary(source: Self.shader, options: nil)) else { return }
        Self.library = library
        func state(_ vertex: String, _ fragment: String) -> (any MTLRenderPipelineState)? {
            let descriptor = MTLRenderPipelineDescriptor()
            (descriptor.vertexFunction, descriptor.fragmentFunction, descriptor.rasterSampleCount) = (library.makeFunction(name: vertex), library.makeFunction(name: fragment), sampleCount)
            let color = descriptor.colorAttachments[0]!
            (color.pixelFormat, color.isBlendingEnabled) = (colorPixelFormat, true)
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor, color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.one, .one, .oneMinusSourceAlpha, .oneMinusSourceAlpha)
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let body = state("sticker_vertex", "sticker_fragment"), let shadow = state("shadow_vertex", "shadow_fragment") else { return }
        pipeline = (body, shadow)
        queue = device.makeCommandQueue()
        texture = try? MTKTextureLoader(device: device).newTexture(cgImage: sticker.image, options: [.SRGB: false, .generateMipmaps: true, .textureUsage: MTLTextureUsage.shaderRead.rawValue])
        let steps = Self.steps
        let list = (0..<steps * steps).flatMap { index -> [UInt16] in
            let a = UInt16(index / steps * (steps + 1) + index % steps), below = a + UInt16(steps + 1)
            return [a, a + 1, below, a + 1, below + 1, below]
        }
        indices = device.makeBuffer(bytes: list, length: list.count * 2)
    }

    /// Xcodeの追加部品を使わずに済むよう、実行するときに組み立てる。
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct In { float2 position; float2 uv; float3 normal; float height; };
    struct Out { float4 position [[position]]; float2 uv; float3 normal; float height; };
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_zero);

    vertex Out sticker_vertex(uint id [[vertex_id]], constant In *points [[buffer(0)]]) {
        In p = points[id];
        return { float4(p.position, 0, 1), p.uv, p.normal, p.height };
    }
    fragment float4 sticker_fragment(Out in [[stage_in]], constant float &side [[buffer(0)]], texture2d<float> image [[texture(0)]]) {
        if (in.normal.z * side < 0) discard_fragment();
        float4 color = image.sample(smooth, in.uv);
        float3 n = normalize(in.normal) * side;
        float lit = dot(n, normalize(float3(-0.35, -0.55, 0.76)));
        if (side < 0) return float4(float3(min(1.0, 0.62 + 0.4 * max(lit, 0.0))) * color.a, color.a);
        return float4(color.rgb * min(1.0, 0.5 + 0.66 * max(lit, 0.0)), color.a);
    }
    // 高いところほど、影は遠く、ぼやける。
    vertex Out shadow_vertex(uint id [[vertex_id]], constant In *points [[buffer(0)]], constant float2 &screen [[buffer(1)]]) {
        In p = points[id];
        float2 shift = float2(0.18, 0.42) * p.height + float2(0, 1.5);
        return { float4(p.position + float2(shift.x, -shift.y) / screen * 2, 0, 1), p.uv, p.normal, p.height };
    }
    fragment float4 shadow_fragment(Out in [[stage_in]], texture2d<float> image [[texture(0)]]) {
        float reach = 0.006 + min(0.085, in.height * 0.0011), sum = 0;
        for (int i = 0; i < 24; i++) {
            float turn = i * 2.39996, far = sqrt((i + 0.5) / 24) * reach;
            sum += image.sample(smooth, in.uv + float2(cos(turn), sin(turn)) * far, level(3)).a;
        }
        return float4(0, 0, 0, sum / 24 * mix(0.3, 0.2, saturate(in.height / 120)));
    }
    """
}
