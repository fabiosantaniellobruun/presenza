import AVFoundation
import MetalKit

/// The end of the countdown: a black fluid closes in from the edges of every screen, a padlock
/// snaps shut on the black, then the screen locks.
final class Curtain {
    static let closing: TimeInterval = 3  // the mask covers the last seconds of the countdown
    static let clip: TimeInterval = 2.2   // length of Lock.mov, rendered by tools/render-lock.swift

    enum Phase { case open, closing, shut }
    private(set) var phase = Phase.open
    private var panels: [NSPanel] = []
    private var padlock: AVPlayerLayer?
    private var next: DispatchWorkItem?

    /// Runs on its own clock: whatever happens to the drawing or to the clip, `lock` gets called.
    func close(over seconds: TimeInterval, onBlack: @escaping () -> Void, lock: @escaping () -> Void) {
        guard phase == .open else { return }
        remove()
        phase = .closing
        let clip = Bundle.main.url(forResource: "Lock", withExtension: "mov").map { AVPlayer(url: $0) }
        for screen in NSScreen.screens {
            let panel = overlayPanel(level: .screenSaver)  // over the menu bar and the Dock
            panel.ignoresMouseEvents = true
            panel.setFrame(screen.frame, display: false)
            let view = NSView()
            view.wantsLayer = true
            panel.contentView = view
            if let fluid = FluidView(filling: view.bounds) {
                fluid.autoresizingMask = [.width, .height]
                fluid.run(to: 1, over: seconds)
                view.addSubview(fluid)
            }
            if screen == .underPointer, let clip {
                let layer = AVPlayerLayer(player: clip), side = min(screen.frame.width, screen.frame.height) * 0.30
                layer.frame = CGRect(x: view.bounds.midX - side / 2, y: view.bounds.midY - side / 2, width: side, height: side)
                layer.zPosition = 1  // over the fluid's own layer
                layer.isHidden = true  // its first frame is black too
                view.layer?.addSublayer(layer)
                padlock = layer
            }
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        after(seconds) {
            self.phase = .shut
            self.panels.forEach { $0.backgroundColor = .black }  // black even if Metal isn't available
            self.padlock?.isHidden = false
            self.padlock?.player?.play()
            onBlack()
            self.after(Self.clip) {
                // `hold` takes over when the lock comes; this is for one that never does
                self.after(2) { self.remove() }
                lock()
            }
        }
    }

    /// You're back: the fluid runs back out to the edges.
    func open() {
        guard phase != .open else { return }
        phase = .open
        padlock?.player?.pause()  // or it would clack anyway
        padlock?.isHidden = true
        for panel in panels {
            panel.backgroundColor = .clear
            panel.contentView?.subviews.forEach { ($0 as? FluidView)?.run(to: 0, over: 0.6) }
        }
        after(0.6) { self.remove() }
    }

    /// The Mac is locking. macOS says so about half a second before its lock screen has faded in: stay up
    /// behind it, or the desktop shows through.
    func hold() {
        phase = .open  // nothing left to call off
        after(2) { self.remove() }  // takes the place of a lock still to come
    }

    func remove() {
        next?.cancel()
        phase = .open
        panels.forEach { $0.orderOut(nil) }
        panels = []
        padlock = nil
    }

    private func after(_ delay: TimeInterval, _ body: @escaping () -> Void) {
        next?.cancel()
        next = DispatchWorkItem(block: body)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: next!)
    }
}

final class FluidView: MTKView, MTKViewDelegate {
    struct Uniforms { var size: SIMD2<Float>, s: Float, time: Float, still: Float }

    static let gpu = MTLCreateSystemDefaultDevice()
    static let queue = gpu?.makeCommandQueue()
    // compiled at run time: a .metallib would need Xcode's separate Metal toolchain download
    static let pipeline: MTLRenderPipelineState? = {
        guard let library = try? gpu?.makeLibrary(source: fluidShader, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "cover")
        d.fragmentFunction = library.makeFunction(name: "fluid")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try? gpu?.makeRenderPipelineState(descriptor: d)
    }()

    private var from = 0.0, to = 0.0, start = CACurrentMediaTime(), duration = 1.0
    private let birth = CACurrentMediaTime() - .random(in: 0..<1000)  // different waves every time
    private let still: Float = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 1 : 0

    init?(filling frame: NSRect) {
        guard Self.pipeline != nil else { return nil }
        super.init(frame: frame, device: Self.gpu)
        delegate = self
        layer?.isOpaque = false
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        // one pixel per point: on a Retina screen it's a quarter of the work, and the moving edge hides it
        autoResizeDrawable = false
        drawableSize = frame.size
    }
    required init(coder: NSCoder) { fatalError("not used") }

    private var progress: Double { from + (to - from) * min((CACurrentMediaTime() - start) / duration, 1) }

    func run(to target: Double, over seconds: TimeInterval) {
        (from, to, start, duration) = (progress, target, CACurrentMediaTime(), seconds)
    }

    /// Drops running ahead of the front, each at its own pace: center and radius (1 = half the screen's height).
    static func drops(_ u: Uniforms) -> [SIMD3<Float>] {
        let box = SIMD2(u.size.x / u.size.y, 1)
        return (0..<9).map { n in
            let i = Float(n), h = (i * 0.618).truncatingRemainder(dividingBy: 1), pace = (i * 0.414 + 0.3).truncatingRemainder(dividingBy: 1)
            let angle = (i + h * 0.8) * 2 * .pi / 9, reach = (box.x * box.x + 1).squareRoot() * (1.12 - u.s * (1.12 + 0.55 * pace))
            let c = (SIMD2(cos(angle), sin(angle)) * reach).clamped(lowerBound: -box - 0.2, upperBound: box + 0.2)
            return SIMD3(c.x + 0.06 * sin(u.time + i), c.y + 0.06 * cos(u.time * 0.8 + i), (0.05 + 0.09 * h) * min(u.s * 4, 1))
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let pipeline = Self.pipeline,
              let commands = Self.queue?.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        // in from the edges at once, then slow and heavy, full black just before the end
        let s = Float(progress + 0.10 * sin(2 * .pi * progress))
        var u = Uniforms(size: SIMD2(Float(drawableSize.width), Float(drawableSize.height)), s: s,
                         time: Float(CACurrentMediaTime() - birth), still: still)
        let drops = Self.drops(u)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(drops, length: MemoryLayout<SIMD3<Float>>.stride * drops.count, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }
}

private let fluidShader = #"""
#include <metal_stdlib>
using namespace metal;

// s: how far the front is, from 0 (open) to 1 (black)
struct Uniforms { float2 size; float s, time, still; };

float hash(float2 p) { p = fract(p * float2(0.1031, 0.1030)); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x); }
float noise(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * f * (f * (f * 6 - 15) + 10);
    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y) * 2 - 1;
}

vertex float4 cover(uint i [[vertex_id]]) { return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1); }

constant float kReach = 0.34;   // how far the waves can get ahead of, or lag behind, the front

// > 0 inside the fluid, roughly a distance (1 = half the height of the screen)
float depth(float2 p, constant Uniforms &u, constant float3 *drops) {
    float s = u.s, t = u.time;
    float2 b = float2(u.size.x / u.size.y, 1) * (1 - s) + kReach * (1 - 2 * s) + 0.02;
    float r = max(min(b.x, b.y), 0.0) * mix(0.25, 1.0, s);
    float2 q = abs(p) - b + r;
    float d = length(max(q, 0)) + min(max(q.x, q.y), 0.0) - r;
    // slow swirls carry the waves along: folds and tongues instead of plain ripples
    float2 w = p + 0.38 * float2(noise(p * 1.3 + float2(0, t * 0.35)), noise(p * 1.3 + float2(7.3, -t * 0.31)));
    d += 0.22 * noise(w * 1.7 + float2(t * 0.22, -t * 0.17)) + 0.07 * noise(w * 4.1 - float2(t * 0.30, t * 0.21));
    // the front swallows the drops with a neck, like a viscous liquid
    for (int i = 0; i < 9; i++) {
        float drop = drops[i].z - length(p - drops[i].xy);
        float k = saturate(0.5 + 0.5 * (d - drop) / 0.16);
        d = mix(drop, d, k) + 0.16 * k * (1 - k);
    }
    return d;
}

fragment float4 fluid(float4 pos [[position]], constant Uniforms &u [[buffer(0)]], constant float3 *drops [[buffer(1)]]) {
    if (u.still > 0) return float4(0, 0, 0, u.s);
    if (u.s >= 1) return float4(0, 0, 0, 1);
    float px = 2 / u.size.y;
    float2 p = (pos.xy * 2 - u.size) / u.size.y;
    float d = depth(p, u, drops), shadow = 0.45 * smoothstep(0.0, 0.1, u.s);
    if (d > 0.45) return float4(0, 0, 0, 1);  // too deep for any reflection
    // a soft shadow on the desktop just ahead of the fluid
    if (d < -px) return float4(0, 0, 0, shadow * exp(d * 16));
    // wet black: the rounded lip and the waves behind it mirror a window up on the left
    const float e = 0.004;
    float2 g = float2(depth(p + float2(e, 0), u, drops), depth(p + float2(0, e), u, drops)) - d;
    float3 n = normalize(float3(-g / e * (0.10 + 1.6 * exp(-max(d, 0.0) * 22)), 1));
    float3 r = reflect(float3(0, 0, -1), n);
    float window = smoothstep(0.35, 0.80, dot(r, normalize(float3(-0.55, -0.75, 0.45))));
    float back = smoothstep(0.55, 0.95, dot(r, normalize(float3(0.75, 0.60, 0.25))));
    float3 c = (float3(0.54, 0.59, 0.68) * window + float3(0.30, 0.26, 0.24) * back) * exp(-max(d, 0.0) * 11);
    c = c * (1 - smoothstep(0.55, 0.9, u.s)) + (hash(pos.xy) - 0.5) / 255;
    float edge = smoothstep(-px, px, d);
    return float4(saturate(c) * edge, mix(shadow, 1.0, edge));
}
"""#
