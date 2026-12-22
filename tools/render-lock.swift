// Renders ../Lock.mov, the padlock that closes just before the screen locks. The picture comes from
// a small path tracer (signed distance fields, GGX metals, softboxes) in a Metal compute shader, the
// clack from a few decaying modes. Not part of the app; run it only to change the clip. Needs ffmpeg:
//
//   swiftc -O tools/render-lock.swift -o build/render-lock
//   build/render-lock still 1.6 build/still.png     one frame, at second 1.6
//   build/render-lock movie Lock.mov                the whole clip (a few minutes)
import AppKit
import Metal
import MetalPerformanceShaders

let size = 720, fps = 60, seconds = 2.2

let shader = #"""
#include <metal_stdlib>
using namespace metal;

struct Params { float time, shutter; uint first, spp, size; float passes; };

// Owen-scrambled Sobol points (Burley 2020): the samples of a pixel spread evenly over lens, lobes and
// time, so far fewer are needed than with random ones. The total per pixel must be a power of two.
uint hashInt(uint x) { x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; return x ^ (x >> 16); }
uint owen(uint x, uint seed) {
    x = reverse_bits(x) + seed;
    x ^= x * 0x6c50b47cu; x ^= x * 0xb82f1e52u; x ^= x * 0xc7afe638u; x ^= x * 0x8d22f6e6u;
    return reverse_bits(x);
}
struct Samples {
    uint seed, index, pair;
    float2 next() {
        uint k = hashInt(seed + pair++ * 0x9e3779b9u), i = owen(index, k), y = 0;
        uint x = reverse_bits(i);
        for (uint v = 1u << 31; i; i >>= 1, v ^= v >> 1) if (i & 1) y ^= v;
        return float2(owen(x, hashInt(k + 1)) >> 8, owen(y, hashInt(k + 2)) >> 8) / 16777216.0;
    }
};

float hash(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
float noise(float3 p) {
    float3 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(mix(hash(i), hash(i + float3(1,0,0)), f.x), mix(hash(i + float3(0,1,0)), hash(i + float3(1,1,0)), f.x), f.y),
               mix(mix(hash(i + float3(0,0,1)), hash(i + float3(1,0,1)), f.x), mix(hash(i + float3(0,1,1)), hash(i + float3(1,1,1)), f.x), f.y), f.z);
}

// MARK: motion

struct Pose { float2x2 turn; float lift, jolt; };

constant float kTurn0 = 0.40, kTurn1 = 1.00, kShut = 1.14;   // `shut`, below, times the clack

Pose pose(float t) {
    float a = -1.10 * (1 - smoothstep(kTurn0, kTurn1, t));
    // pushed down faster and faster, stops dead, then the whole lock shakes a little
    float push = saturate((t - (kTurn1 - 0.03)) / (kShut - kTurn1 + 0.03));
    float after = max(t - kShut, 0.0);
    float ring = exp(-after * 16) * sin(after * 62) * step(kShut, t);
    Pose q;
    q.turn = float2x2(cos(a), -sin(a), sin(a), cos(a));
    q.lift = 0.52 * (1 - push * push) + 0.016 * max(ring, 0.0);
    q.jolt = -0.030 * ring;
    return q;
}

// MARK: scene

float roundRect(float2 p, float2 b, float r) { float2 q = abs(p) - b + r; return length(max(q, 0)) + min(max(q.x, q.y), 0.0) - r; }
float extrude(float d, float z, float h, float r) { float2 w = float2(d + r, abs(z) - h + r); return min(max(w.x, w.y), 0.0) + length(max(w, 0)) - r; }
float cutSmooth(float a, float b, float k) { float h = max(k - abs(a + b), 0.0) / k; return max(a, -b) + h * h * k * 0.25; }

constant float kLeg = 0.52, kTube = 0.150, kTop = 0.62;     // shackle half width, tube radius, top of the body
constant float3 kPlug = float3(0, -0.10, 0);

float shackle(float3 p, thread const Pose &q) {
    p.y -= q.lift;
    p.x += kLeg; p.xz = q.turn * p.xz; p.x -= kLeg;          // swings around the long leg, on the left
    float3 a = p - float3(0, kTop + 0.46, 0);
    float d = a.y > 0 ? length(float2(length(a.xy) - kLeg, a.z)) - kTube
                      : length(float2(abs(a.x) - kLeg, a.z)) - kTube;
    // the free leg is short, with a chamfered tip and the notch the latch bites into
    float tip = kTop - 0.40;
    d = max(d, kTop - 0.60 - p.y - q.lift);                  // the long leg stays inside the body
    float end = p.x > 0 ? max(tip - p.y, (tip - p.y + length(float2(p.x - kLeg, p.z)) - kTube + 0.05) * 0.7071) : -10.0;
    d = max(d, end);
    float notch = max(abs(p.y - tip - 0.17) - 0.045, (kLeg - 0.075) - p.x + 0.0);
    if (p.x > 0) d = max(d, -max(notch, p.x - (kLeg - 0.075)));
    return d;
}

float keyway(float2 p) {
    float hole = length(p - float2(0, 0.055)) - 0.052;
    float slot = max(abs(p.x) - 0.021 - 0.10 * max(-p.y - 0.02, 0.0) , abs(p.y + 0.055) - 0.115);
    return min(hole, slot);
}

// distance and material: 0 brass body, 1 shackle steel, 2 plug steel, 3 collars
float2 map(float3 p, thread const Pose &q) {
    p.y -= q.jolt;
    float body = extrude(roundRect(p.xy - float2(0, -0.10), float2(0.90, 0.72), 0.17), p.z, 0.34, 0.042);
    float2 legs = float2(abs(p.x) - kLeg, p.z);
    float bore = max(length(legs) - kTube - 0.022, kTop - 0.62 - p.y);
    // countersink around the holes
    body = cutSmooth(body, max(length(legs) - 0.235, kTop - 0.028 - p.y), 0.02);
    body = cutSmooth(body, bore, 0.015);
    float3 c = p - kPlug;
    float rad = length(c.xy);
    body = cutSmooth(body, max(rad - 0.300, 0.34 - 0.05 - c.z), 0.022);
    float2 r = float2(body, 0);

    float collar = extrude(abs(length(legs) - 0.204) - 0.022, p.y - (kTop - 0.05), 0.055, 0.010);
    if (collar < r.x) r = float2(collar, 3);

    float ring = extrude(abs(rad - 0.268) - 0.024, c.z - 0.30, 0.050, 0.012);
    float plug = extrude(rad - 0.236, c.z - 0.24, 0.085, 0.012);
    plug = cutSmooth(plug, max(keyway(c.xy), 0.10 - c.z), 0.008);
    float steel = min(ring, plug);
    if (steel < r.x) r = float2(steel, 2);

    float s = shackle(p, q);
    if (s < r.x) r = float2(s, 1);
    return r;
}

float3 normalAt(float3 p, thread const Pose &q) {
    const float2 e = float2(1, -1) * 6e-4;
    return normalize(e.xyy * map(p + e.xyy, q).x + e.yyx * map(p + e.yyx, q).x + e.yxy * map(p + e.yxy, q).x + e.xxx * map(p + e.xxx, q).x);
}

// MARK: lights: softboxes at a finite distance, so flat faces get gradients and not one flat tone

struct Light { float3 c, u, v, e; };
constant Light lights[] = {
    { float3(-3.4, 4.6, 5.0), float3(1.9, 0.5, 1.0),  float3(0.0, 1.3, -1.3), float3(7.0, 6.7, 6.2) },     // key, upper left
    { float3( 4.6, 0.8, 2.2), float3(0.25, 0, -0.55), float3(0, 3.0, 0),      float3(11.0, 11.6, 12.6) },   // strip on the right
    { float3(-4.8, 0.8, -1.6), float3(0.35, 0, -0.9), float3(0, 3.2, 0),      float3(12.0, 11.4, 10.6) },   // rim, back left
    { float3( 0.5, 5.6, -1.4), float3(2.8, 0, 0),     float3(0, 0.2, 0.7),    float3(9.0, 9.2, 9.6) },      // strip above
    { float3(-5.0, 0.9, 9.0), float3(2.6, 0, 1.0),    float3(0, 2.7, 0),      float3(2.5, 2.4, 2.3) },      // card the front face mirrors, off centre: a gradient
    { float3( 1.0, 0.0, 11.0), float3(5.0, 0, 0),     float3(0, 4.0, 0),      float3(0.20, 0.20, 0.21) },   // faint fill
    { float3( 3.4, -0.4, -6.0), float3(1.5, 0, 0.6),  float3(0, 2.6, 0),      float3(1.5, 1.5, 1.6) },      // seen in the right side of the body
    { float3( 0.0, -4.6, 2.5), float3(3.0, 0, 0),     float3(0, 0, 1.8),      float3(0.55, 0.42, 0.30) },   // warm bounce from below
};

float3 lightAlong(float3 o, float3 d, float on) {
    float3 sum = 0;
    for (constant Light &l : lights) {
        float3 n = normalize(cross(l.u, l.v));
        float t = dot(l.c - o, n) / dot(d, n);
        if (!(t > 0)) continue;
        float3 h = o + d * t - l.c;
        float a = abs(dot(h, l.u) / dot(l.u, l.u)), b = abs(dot(h, l.v) / dot(l.v, l.v));
        if (a > 1 || b > 1) continue;
        sum += l.e * (1 - smoothstep(0.55, 1.0, a)) * (1 - smoothstep(0.55, 1.0, b)) * (1 - 0.45 * (a * a + b * b) * 0.5);
    }
    return sum * on;
}

// hairline scratches: a few random segments on the front face
float scratches(float2 p) {
    float g = 0;
    for (int i = 0; i < 26; i++) {
        float3 k = float3(i * 1.7, i * 3.1, 5);
        float2 a = (float2(hash(k), hash(k + 11)) - 0.5) * float2(1.7, 1.4) + float2(0, -0.1);
        float w = hash(k + 23) * 3.14, len = 0.04 + 0.30 * pow(hash(k + 31), 3.0);
        float2 dir = float2(cos(w), sin(w)), e = p - a;
        float along = dot(e, dir), off = dot(e, float2(-dir.y, dir.x)) + 0.02 * sin(along * 9);
        g += (1 - smoothstep(0.0006, 0.0028, abs(off))) * (1 - smoothstep(len * 0.6, len, abs(along))) * (0.4 + 0.6 * hash(k + 41));
    }
    return min(g, 1.0);
}

// MARK: tracing

bool march(float3 o, float3 d, thread const Pose &q, thread float3 &p, thread float &id) {
    float3 oc = o - float3(0, 0.45, 0);
    float b = dot(oc, d), c = dot(oc, oc) - 2.0 * 2.0, h = b * b - c;
    if (h < 0) return false;
    h = sqrt(h);
    float t = max(-b - h, 0.0), end = -b + h;
    for (int i = 0; i < 200 && t < end; i++) {
        float2 m = map(o + d * t, q);
        if (m.x < 2.5e-4) { p = o + d * t; id = m.y; return true; }
        t += m.x * 0.9;
    }
    return false;
}

float3 sampleVNDF(float3 v, float ax, float ay, float2 u) {
    float3 vh = normalize(float3(ax * v.x, ay * v.y, v.z));
    float l2 = vh.x * vh.x + vh.y * vh.y;
    float3 t1 = l2 > 0 ? float3(-vh.y, vh.x, 0) / sqrt(l2) : float3(1, 0, 0), t2 = cross(vh, t1);
    float r = sqrt(u.x), phi = 2 * M_PI_F * u.y, a = r * cos(phi), b = r * sin(phi), s = 0.5 * (1 + vh.z);
    b = (1 - s) * sqrt(1 - a * a) + s * b;
    float3 nh = a * t1 + b * t2 + sqrt(max(0.0, 1 - a * a - b * b)) * vh;
    return normalize(float3(ax * nh.x, ay * nh.y, max(1e-6, nh.z)));
}
float lambda(float3 v, float ax, float ay) { return 0.5 * (sqrt(1 + (ax * ax * v.x * v.x + ay * ay * v.y * v.y) / (v.z * v.z)) - 1); }

float3 trace(float3 o, float3 d, float time, thread Samples &rng) {
    Pose q = pose(time);
    // the lights come up on the open lock and go down after it has shut
    float on = smoothstep(0.0, 0.42, time) * (1 - smoothstep(1.88, 2.16, time));
    float3 sum = 0, thr = 1;
    for (int bounce = 0; bounce < 7; bounce++) {
        float3 p; float id;
        if (!march(o, d, q, p, id)) { if (bounce) sum += thr * min(lightAlong(o, d, on), 14.0); break; }
        float3 ng = normalAt(p, q), n = ng, t, f0;
        float ax, ay;
        float3 m = p; m.y -= q.jolt;
        float smudge = noise(m * 3.1 + 4) * 0.45 + noise(m.zxy * 7.3 + m.yzx * 2.1) * 0.35 + noise(m.yzx * 17.0) * 0.2;
        if (id == 0) {                                       // satin brass, brushed sideways
            bool flat_ = abs(ng.y) > 0.75;
            float3 k = flat_ ? float3(3, 3, 1) : float3(3, 1, 3);
            float g = noise(m * k * float3(1, 130, 130) * (flat_ ? float3(1,0,1) : float3(1,1,0.02)))
                    + 0.6 * noise(m * k * float3(0.6, 47, 47) * (flat_ ? float3(1,0,1) : float3(1,1,0.02)) + 9) - 0.8;
            n = normalize(n + (flat_ ? float3(0, 0, 1) : float3(0, 1, 0)) * g * 0.055);
            t = normalize(cross(flat_ ? float3(0, 0, 1) : float3(0, 1, 0), n));
            ax = 0.07 + 0.10 * smudge; ay = 0.17 + 0.14 * smudge;
            n = normalize(n + (float3(noise(m * 2.3), noise(m * 2.3 + 5), 0.5) - 0.5) * 0.035);   // never perfectly flat
            f0 = mix(float3(0.91, 0.68, 0.35), float3(0.84, 0.58, 0.28), smoothstep(0.35, 0.75, smudge));
            if (ng.z > 0.9) {
                float g2 = scratches(m.xy);
                n = normalize(n + float3(0.10, 0.16, 0) * g2);
                ax = mix(ax, 0.10, g2); ay = mix(ay, 0.12, g2);
            }
            // grime where the plug meets the body, and nothing but dark behind the keyhole
            float rad = length(m.xy - kPlug.xy);
            f0 *= m.z > 0 && rad < 0.29 ? 0.03 : 0.55 + 0.45 * smoothstep(0.300, 0.345, rad);
        } else if (id == 1) {                                // hardened, polished steel
            n = normalize(n + (float3(noise(m * 60), noise(m * 60 + 7), noise(m * 60 + 13)) - 0.5) * 0.010);
            t = normalize(cross(n, abs(n.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0)));
            ax = ay = 0.045 + 0.10 * smoothstep(0.42, 0.75, smudge);
            f0 = float3(0.63, 0.63, 0.64);
        } else {                                             // turned steel: brushed in circles
            float3 c = m - kPlug;
            if (id == 3) c = float3(abs(m.x) - kLeg, m.z, 0);
            float2 r2 = normalize(c.xy + 1e-5);
            float3 out = id == 3 ? float3(r2.x * sign(m.x), 0, r2.y) : float3(r2, 0);
            n = normalize(n + out * (noise(float3(length(c.xy) * 230, 0, 3)) - 0.5) * 0.07);
            t = normalize(cross(out, n) + 1e-5);
            ax = 0.09; ay = 0.24;
            f0 = id == 3 ? float3(0.50, 0.50, 0.51) : float3(0.60, 0.59, 0.57);
        }
        float3 v = -d;
        if (dot(n, v) <= 0.02) n = ng;
        t = normalize(t - n * dot(t, n));
        float3 bt = cross(n, t);
        float3 lv = float3(dot(v, t), dot(v, bt), max(dot(v, n), 1e-3));
        float3 lh = sampleVNDF(lv, ax, ay, rng.next());
        float3 ll = reflect(-lv, lh);
        if (ll.z <= 0) break;
        float lamV = lambda(lv, ax, ay);
        thr *= (f0 + (1 - f0) * pow(1 - saturate(dot(lv, lh)), 5.0)) * (1 + lamV) / (1 + lamV + lambda(ll, ax, ay));
        d = normalize(t * ll.x + bt * ll.y + n * ll.z);
        if (dot(d, ng) <= 0) break;
        o = p + ng * 1.5e-3;
        if (max(thr.x, max(thr.y, thr.z)) < 0.01) break;
    }
    return sum;
}

kernel void render(texture2d<float, access::read_write> acc [[texture(0)]], constant Params &P [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float3 sum = 0;
    for (uint s = 0; s < P.spp; s++) {
        Samples rng { hashInt(id.y * P.size + id.x) ^ hashInt(uint(P.time * 1000)), P.first + s, 0 };
        float time = P.time + P.shutter * rng.next().x;
        float k = time / 2.2, yaw = mix(0.50, 0.30, k), pitch = mix(0.20, 0.15, k), dist = mix(12.6, 11.8, k);
        float3 look = float3(0, 0.56, 0);
        float3 fwd = -float3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch));
        float3 right = normalize(cross(fwd, float3(0, 1, 0))), up = cross(right, fwd);
        // gaussian pixel filter
        float2 u = rng.next();
        float2 j = sqrt(-2 * log(max(u.x, 1e-6))) * float2(cos(2 * M_PI_F * u.y), sin(2 * M_PI_F * u.y)) * 0.45;
        float2 uv = ((float2(id) + 0.5 + j) / P.size * 2 - 1) * float2(1, -1);
        float3 dir = normalize(fwd * 5.5 + right * uv.x + up * uv.y);
        // thin lens, focused on the front of the lock
        float2 l = rng.next(); float lr = sqrt(l.x) * 0.075, la = 2 * M_PI_F * l.y;
        float3 eye = look - fwd * dist, focus = eye + dir * ((dist - 0.42) / dot(dir, fwd));
        eye += (right * cos(la) + up * sin(la)) * lr;
        float3 c = trace(eye, normalize(focus - eye), time, rng);
        if (all(isfinite(c))) sum += c;
    }
    acc.write(acc.read(id) + float4(sum / P.spp, 1), id);
}

float3 film(float3 x) { return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)); }

kernel void develop(texture2d<float> acc [[texture(0)]], texture2d<float> glow [[texture(1)]], texture2d<float> halo [[texture(2)]],
                    device ushort4 *out [[buffer(0)]], constant Params &P [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float3 c = (acc.read(id).rgb * 0.93 + glow.read(id).rgb * 0.05 + halo.read(id).rgb * 0.02) / P.passes;
    c = film(c * 0.80);
    // the frame must melt into the black screen: exactly 0 well before its border
    float2 uv = (float2(id) + 0.5) / P.size * 2 - 1;
    c = max(c - 0.0012, 0) * (1 - smoothstep(0.80, 0.97, length(uv)));
    c = select(1.055 * pow(c, 1 / 2.4) - 0.055, c * 12.92, c < 0.0031308);
    out[id.y * P.size + id.x] = ushort4(ushort3(saturate(c) * 65535 + 0.5), 65535);
}
"""#

// MARK: the clack: every hit rings a few inharmonic modes, low ones for the brass body, high ones for
// the steel shackle, under a burst of noise for the contact

let rate = 48000.0, shut = 1.14  // the same moment as kShut in the shader

func clack() -> [Float] {
    var out = [Double](repeating: 0, count: Int(seconds * rate)), rng = SystemRandomNumberGenerator()
    func noise() -> Double { .random(in: -1...1, using: &rng) }
    //           Hz, loudness, seconds to fade to 1/e
    let modes = [(178.0, 0.55, 0.030), (423, 0.80, 0.024), (791, 0.85, 0.020), (1268, 0.75, 0.022), (2137, 0.62, 0.026), (2161, 0.35, 0.022),
                 (3184, 0.52, 0.027), (4493, 0.38, 0.021), (4527, 0.22, 0.018), (6240, 0.28, 0.014), (8370, 0.18, 0.010), (11200, 0.10, 0.008)]
    func hit(at time: Double, _ gain: Double, pitch: Double, damping: Double, noise burst: Double) {
        var last = 0.0
        for i in Int(time * rate)..<min(Int((time + 0.4) * rate), out.count) {
            let t = Double(i) / rate - time, attack = min(t / 0.00025, 1), n = noise()
            var v = (n - last) * burst * exp(-t / 0.0035)  // differenced: brighter than plain noise
            last = n
            for (f, a, fade) in modes { v += a * sin(2 * .pi * f * pitch * t) * exp(-t * damping / fade) }
            out[i] += v * gain * attack
        }
    }
    // the shackle slides in, the latch clicks over it, it bottoms out, and a last rattle
    var smooth = 0.0
    for i in Int((shut - 0.15) * rate)..<Int(shut * rate) {
        smooth += (noise() - smooth) * 0.45
        out[i] += smooth * 0.10 * pow((Double(i) / rate - shut + 0.15) / 0.15, 2)
    }
    hit(at: shut - 0.024, 0.30, pitch: 1.42, damping: 2.2, noise: 0.9)
    hit(at: shut, 1.00, pitch: 1.00, damping: 1.0, noise: 0.8)
    hit(at: shut + 0.046, 0.13, pitch: 1.18, damping: 1.6, noise: 0.5)
    hit(at: shut + 0.083, 0.05, pitch: 1.24, damping: 1.8, noise: 0.4)
    // a small dark room around it
    let dry = out
    for (delay, gain) in [(0.0113, 0.16), (0.0171, 0.13), (0.0237, 0.11), (0.0319, 0.085), (0.0433, 0.065), (0.0587, 0.045), (0.0791, 0.030), (0.1063, 0.018)] {
        var low = 0.0
        for i in Int(delay * rate)..<out.count { low += (dry[i - Int(delay * rate)] - low) * 0.35; out[i] += low * gain }
    }
    let peak = out.map(abs).max()!
    return out.map { Float(tanh($0 / peak * 1.6) / tanh(1.6) * 0.5) }
}

// MARK: rendering

struct Params { var time: Float, shutter: Float, first: UInt32, spp: UInt32, size: UInt32, passes: Float }

let device = MTLCreateSystemDefaultDevice()!, commands = device.makeCommandQueue()!
let library = try device.makeLibrary(source: shader, options: nil)
let render = try device.makeComputePipelineState(function: library.makeFunction(name: "render")!)
let develop = try device.makeComputePipelineState(function: library.makeFunction(name: "develop")!)
let grid = MTLSize(width: size, height: size, depth: 1), group = MTLSize(width: 16, height: 16, depth: 1)
let out = device.makeBuffer(length: size * size * 8, options: .storageModeShared)!

func texture() -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: size, height: size, mipmapped: false)
    d.usage = [.shaderRead, .shaderWrite]
    d.storageMode = .private
    return device.makeTexture(descriptor: d)!
}

func frame(at time: Double, passes: Int, spp: Int = 16) {
    let acc = texture(), glow = texture(), halo = texture()
    var p = Params(time: Float(time), shutter: Float(0.5 / Double(fps)), first: 0, spp: UInt32(spp), size: UInt32(size), passes: Float(passes))
    for pass in 0..<passes {  // short command buffers: a long one would freeze the display
        p.first = UInt32(pass * spp)
        let cb = commands.makeCommandBuffer()!, e = cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(render)
        e.setTexture(acc, index: 0)
        e.setBytes(&p, length: MemoryLayout<Params>.stride, index: 0)
        e.dispatchThreads(grid, threadsPerThreadgroup: group)
        e.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        if let error = cb.error { fatalError("\(error)") }
    }
    let cb = commands.makeCommandBuffer()!
    MPSImageGaussianBlur(device: device, sigma: Float(size) / 200).encode(commandBuffer: cb, sourceTexture: acc, destinationTexture: glow)
    MPSImageGaussianBlur(device: device, sigma: Float(size) / 38).encode(commandBuffer: cb, sourceTexture: acc, destinationTexture: halo)
    let e = cb.makeComputeCommandEncoder()!
    e.setComputePipelineState(develop)
    e.setTextures([acc, glow, halo], range: 0..<3)
    e.setBuffer(out, offset: 0, index: 0)
    e.setBytes(&p, length: MemoryLayout<Params>.stride, index: 1)
    e.dispatchThreads(grid, threadsPerThreadgroup: group)
    e.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
}

let args = CommandLine.arguments
if args.count == 4, args[1] == "still", let time = Double(args[2]) {
    frame(at: time, passes: 128)
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue).union(.byteOrder16Little)
    let ctx = CGContext(data: out.contents(), width: size, height: size, bitsPerComponent: 16, bytesPerRow: size * 8,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue)!
    try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
} else if args.count == 3, args[1] == "movie" {
    let ffmpeg = Process(), pipe = Pipe(), sound = FileManager.default.temporaryDirectory.appendingPathComponent("clack.f32")
    try clack().withUnsafeBytes { try Data($0).write(to: sound) }
    ffmpeg.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    ffmpeg.arguments = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgba64le", "-s", "\(size)x\(size)", "-r", "\(fps)", "-i", "-",
                        "-f", "f32le", "-ar", "\(Int(rate))", "-ac", "1", "-i", sound.path, "-c:a", "alac",
                        "-vf", "scale=out_color_matrix=bt709:out_range=tv,setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709", "-c:v", "libx265", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p10le",
                        "-x265-params", "log-level=error:colorprim=bt709:transfer=bt709:colormatrix=bt709", "-tag:v", "hvc1", args[2]]
    ffmpeg.standardInput = pipe
    try ffmpeg.run()
    for i in 0..<Int(seconds * Double(fps)) {
        frame(at: Double(i) / Double(fps), passes: 128)
        try pipe.fileHandleForWriting.write(contentsOf: Data(bytesNoCopy: out.contents(), count: out.length, deallocator: .none))
        FileHandle.standardError.write(Data("\rframe \(i + 1)".utf8))
    }
    try pipe.fileHandleForWriting.close()
    ffmpeg.waitUntilExit()
    exit(ffmpeg.terminationStatus)
} else {
    print("usage: render-lock still <second> <file.png> | movie <file.mov>")
    exit(2)
}
