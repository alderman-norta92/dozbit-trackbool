/// Dozbit in one fragment shader, plus a pass that bakes his skin once at launch.
/// - `skin` paints the zigzags on the sphere: change it to give him a new coat,
/// - `face` paints his eyes and smirk, live, from the numbers in `DozbitFace`,
/// - `base` is his two rollers, as signed distance fields,
/// - `trace` puts them together: an exact ray/ellipsoid hit for the ball (the
///   ellipsoid is the squish) and a short ray march for the rollers.
/// Four rotated-grid samples per pixel give smooth edges.
enum DozbitShader {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct U {
    float4 camPos, camRight, camUp, camFwd;
    float4 ballCenter;   // xyz
    float4 ballScale;    // xyz
    float4 ballRotInv;   // quaternion world -> ball local
    float4 glow;         // rgb roller tip emission
    float4 eyes;         // x: left open, y: right open, z: happy, w: grin
    float4 gaze;         // xy: pupils, z: left tip brightness, w: right tip brightness
    float4 params;       // x: tan(fov/2), y: aspect
    float4 viewport;     // xy: drawable size in pixels
};

struct VOut { float4 pos [[position]]; };

vertex VOut vmain(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return o;
}

// MARK: Colours (sRGB hex)

static float3 hex(uint c) {
    float3 s = float3((c >> 16) & 255, (c >> 8) & 255, c & 255) / 255.0;
    return select(pow((s + 0.055) / 1.055, 2.4), s / 12.92, s <= 0.04045);
}
constant uint GRAPE = 0x5A1E9E, LAVENDER = 0xCC9BFA, ORCHID = 0xC247CF;
constant uint PEACH = 0xFFA57F, INK = 0x24122F, CORAL = 0xF45462;

// MARK: Skin

/// Each zigzag: longitude, latitude, rotation (degrees), colour (0 lavender, 1 orchid).
/// The face is at (0, 0), so the front middle is left clear.
constant float4 ZIGZAGS[] = {
    float4(  8,  50,   8, 0), float4( 84,  40,  -4, 1), float4(150,  46,  12, 0), float4(222,  38,  -8, 1), float4(292,  44,  10, 1),
    float4( 79, -12,  14, 1), float4(134, -12, -10, 0), float4(186,  -6,   8, 1), float4(240, -14,  -6, 0), float4(289, -12,  12, 0),
    float4( 34, -50,   6, 0), float4(104, -56, -12, 1), float4(172, -52,  10, 0), float4(248, -56,  -4, 1), float4(322, -48,  12, 1),
    float4(  0,  90,  40, 1), float4(  0, -90, 110, 0),
};
constant int ZIGZAG_COUNT = 17;

static float sdBox2(float2 p, float2 c, float2 h) {
    float2 d = abs(p - c) - h;
    return max(d.x, d.y);
}

/// Three uneven treads and two drops, slanted, in degrees. Uneven on purpose:
/// you can tell which way he's rolling from any piece of it.
static float zigzag(float2 p) {
    p.x += p.y * 0.35;
    const float w = 6.2;
    float d = sdBox2(p, float2(-17,  15), float2(9 + w, w));
    d = min(d, sdBox2(p, float2( -8,   7.5), float2(w, 7.5 + w)));
    d = min(d, sdBox2(p, float2( -1,   0), float2(7 + w, w)));
    d = min(d, sdBox2(p, float2(  6,  -7.5), float2(w, 7.5 + w)));
    d = min(d, sdBox2(p, float2( 16, -15), float2(10 + w, w)));
    return d;
}

static float3 skin(float3 d) {
    float3 col = hex(GRAPE);
    for (int i = 0; i < ZIGZAG_COUNT; i++) {
        float4 z = ZIGZAGS[i];
        float lon = z.x * M_PI_F / 180.0, lat = z.y * M_PI_F / 180.0, rot = z.z * M_PI_F / 180.0;
        float3 c = float3(cos(lat) * sin(lon), sin(lat), cos(lat) * cos(lon));
        float3 east = float3(cos(lon), 0, -sin(lon)), north = cross(c, east);
        // Unroll the sphere around the zigzag's centre, so poles don't pinch.
        float2 t = float2(dot(d, east), dot(d, north));
        float2 p = t / max(length(t), 1e-5) * acos(clamp(dot(d, c), -1.0, 1.0)) * 180.0 / M_PI_F;
        p = float2(p.x * cos(rot) + p.y * sin(rot), -p.x * sin(rot) + p.y * cos(rot));
        col = mix(hex(z.w < 0.5 ? LAVENDER : ORCHID), col, smoothstep(-0.15, 0.15, zigzag(p)));
    }
    return col;
}

/// Bakes `skin` into an equirectangular texture.
fragment float4 fskin(VOut in [[stage_in]], constant float2 &size [[buffer(0)]]) {
    float2 uv = in.pos.xy / size;
    float a = (uv.x - 0.5) * 2.0 * M_PI_F, b = uv.y * M_PI_F;
    return float4(skin(float3(sin(b) * sin(a), cos(b), sin(b) * cos(a))), 1.0);
}

// MARK: Face

/// A round-ended stroke along y = k x^2, for |x| < w.
static float stroke(float2 p, float k, float w, float r) {
    float x = clamp(p.x, -w, w), slope = 2.0 * k * x;
    float d = abs(p.x) < w ? abs(p.y - k * x * x) / sqrt(1.0 + slope * slope) : length(p - float2(x, k * x * x));
    return d - r;
}

/// Paints one eye. Open, it's a disc cut by a straight lid; closed, a curved
/// line that droops when he's "asleep" and arches when he's happy.
static float3 eye(float3 col, float2 p, float side, float open, float happy, float2 gaze) {
    const float R = 0.25, PR = 0.112;
    float lid = mix(-R, R * 1.02, open);
    if (open > 0.02) {
        // Nearly shut, the disc rides up so the slit sits right on the closed line.
        float2 closed = p;
        p.y -= 0.13 * (1.0 - smoothstep(0.1, 0.5, open));
        float white = max(length(p) - R, p.y - lid - 0.16 * side * p.x);
        float2 c = float2(gaze.x * (R - PR), min(gaze.y * (R - PR), lid - PR * 0.3));
        float3 fill = mix(hex(INK), hex(PEACH), smoothstep(-0.004, 0.004, length(p - c) - PR));
        col = mix(fill, col, smoothstep(-0.004, 0.004, white));
        p = closed;
    }
    float r = 0.042 * (1.0 - smoothstep(0.1, 0.35, open));
    if (r > 0.002) {
        float line = stroke(p - float2(0, mix(-0.12, 0.05, happy)), mix(1.35, -2.3, happy), mix(0.235, 0.2, happy), r);
        col = mix(hex(PEACH), col, smoothstep(-0.004, 0.004, line));
    }
    return col;
}

/// `f` is the angle from the middle of the face, in radians (x right, y up).
static float3 face(float3 col, float2 f, constant U &u) {
    float happy = u.eyes.z, grin = u.eyes.w;
    col = eye(col, f - float2(-0.345, 0.12), -1.0, u.eyes.x, happy, u.gaze.xy);
    col = eye(col, f - float2( 0.345, 0.12),  1.0, u.eyes.y, happy, u.gaze.xy);
    // The smirk: a tilted curve whose right corner hooks up and thickens.
    float tilt = 0.36 * (1.0 - happy);
    float2 m = f - float2(0.03, -0.32);
    m = float2(m.x * cos(tilt) + m.y * sin(tilt), -m.x * sin(tilt) + m.y * cos(tilt));
    float w = mix(0.10, 0.225, grin);
    float line = stroke(m, mix(1.4, 1.9, grin), w, 0.032 + 0.014 * grin * m.x / w * (1.0 - happy));
    return mix(hex(PEACH), col, smoothstep(-0.004, 0.004, line));
}

// MARK: Base

constant float ROLLER_R = 0.26, ROLLER_X = 0.6, ROLLER_HALF = 0.56, ROLLER_TOE = 0.1;
constant float ROLLER_Y = -1.1080;   // the rollers touch the unit ball

/// One roller, in its own space: a rounded cylinder along z.
static float3 rollerSpace(float3 p, float side) {
    p -= float3(side * ROLLER_X, ROLLER_Y, 0);
    float c = cos(ROLLER_TOE), s = sin(ROLLER_TOE) * side;   // toes point out
    return float3(p.x * c - p.z * s, p.y, p.x * s + p.z * c);
}

static float roller(float3 q) {
    const float round = 0.05;
    float2 d = abs(float2(length(q.xy), q.z)) - float2(ROLLER_R, ROLLER_HALF) + round;
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - round;
}

static float base(float3 p) { return min(roller(rollerSpace(p, -1.0)), roller(rollerSpace(p, 1.0))); }

static float3 baseNormal(float3 p) {
    const float e = 0.0015;
    return normalize(float3(
        base(p + float3(e, 0, 0)) - base(p - float3(e, 0, 0)),
        base(p + float3(0, e, 0)) - base(p - float3(0, e, 0)),
        base(p + float3(0, 0, e)) - base(p - float3(0, 0, e))));
}

// MARK: Light

constant float3 L_KEY = float3(-0.3714, 0.7428, 0.5571);
constant float3 L_RIM = float3(0.5571, 0.3714, -0.7428);
constant float3 C_KEY = float3(1.0, 0.97, 0.94) * 2.05;
constant float3 C_RIM = float3(0.85, 0.85, 1.0) * 1.1;

static float3 qrot(float4 q, float3 v) {
    float3 t = 2.0 * cross(q.xyz, v);
    return v + q.w * t + cross(q.xyz, t);
}

/// Soft vinyl: mostly diffuse, a broad highlight, and a pale grazing edge that
/// keeps him visible on a dark desktop.
static float3 shade(float3 N, float3 V, float3 albedo, float ao) {
    float wrap = max((dot(N, L_KEY) + 0.25) / 1.25, 0.0);
    float3 col = albedo * (wrap * C_KEY + max(dot(N, L_RIM), 0.0) * C_RIM);
    col += albedo * mix(float3(0.16, 0.13, 0.2), float3(0.5), N.y * 0.5 + 0.5) * ao;
    float3 H = normalize(L_KEY + V);
    col += C_KEY * pow(max(dot(N, H), 0.0), 38.0) * 0.07;
    float edge = pow(1.0 - max(dot(N, V), 0.0), 4.0);
    col += float3(0.62, 0.55, 0.8) * edge * 0.4 * ao;
    return col;
}

static float4 trace(float3 ro, float3 rd, constant U &u, texture2d<float> tex, sampler s) {
    float3 C = u.ballCenter.xyz, S = u.ballScale.xyz;

    // Ball: unit sphere in squished space.
    float tBall = 1e9;
    float3 pu;
    {
        float3 o = (ro - C) / S, d = rd / S;
        float a = dot(d, d), b = dot(o, d), c = dot(o, o) - 1.0;
        float h = b * b - a * c;
        if (h >= 0.0) {
            float t = (-b - sqrt(h)) / a;
            if (t > 0.0) { tBall = t; pu = o + d * t; }
        }
    }

    // Rollers: march inside their bounding sphere, up to the ball.
    float tBase = 1e9;
    {
        float3 oc = ro - float3(0, ROLLER_Y, 0);
        float b = dot(oc, rd), c = dot(oc, oc) - 1.25 * 1.25;
        float h = b * b - c;
        if (h > 0.0) {
            float t = max(-b - sqrt(h), 0.0), tEnd = min(-b + sqrt(h), tBall);
            for (int i = 0; i < 64 && t < tEnd; i++) {
                float d = base(ro + rd * t);
                if (d < 0.0008) { tBase = t; break; }
                t += d;
            }
        }
    }

    float3 V = -rd;
    if (tBall < tBase) {
        float3 P = ro + rd * tBall;
        float3 local = qrot(u.ballRotInv, pu);
        float lat = acos(clamp(normalize(local).y, -1.0, 1.0)) / M_PI_F;
        float2 uv = float2(atan2(local.x, local.z) / (2.0 * M_PI_F) + 0.5, lat);
        float3 albedo = tex.sample(s, uv, level(1.0)).rgb;
        if (local.z > 0.4) {
            float2 f = local.xy / max(length(local.xy), 1e-5) * acos(clamp(local.z, -1.0, 1.0));
            albedo = face(albedo, f, u);
        }
        float ao = clamp(base(P) / 0.3, 0.35, 1.0);
        return float4(shade(normalize(pu / S), V, albedo, ao), 1.0);
    }

    if (tBase < 1e8) {
        float3 P = ro + rd * tBase;
        float side = P.x < 0.0 ? -1.0 : 1.0;
        float3 q = rollerSpace(P, side);
        float lit = side < 0.0 ? u.gaze.z : u.gaze.w;
        float ao = clamp((length((P - C) / S) - 1.0) / 0.35, 0.3, 1.0);
        float3 col = shade(baseNormal(P), V, hex(CORAL), ao);
        // The front tip is a lamp, with a little spill down the roller.
        float lamp = smoothstep(ROLLER_HALF - 0.035, ROLLER_HALF - 0.01, q.z);
        col += u.glow.rgb * lit * 0.8 * exp(-max(ROLLER_HALF - q.z, 0.0) * 9.0);
        col = mix(col, u.glow.rgb * (0.3 + 1.9 * lit), lamp);
        return float4(col, 1.0);
    }
    return float4(0.0);
}

fragment float4 fmain(VOut in [[stage_in]], constant U &u [[buffer(0)]],
                      texture2d<float> tex [[texture(0)]], sampler s [[sampler(0)]]) {
    const float2 offs[4] = { float2(-0.125, -0.375), float2(0.375, -0.125),
                             float2(0.125, 0.375), float2(-0.375, 0.125) };
    float4 acc = float4(0.0);
    for (int i = 0; i < 4; i++) {
        float2 px = in.pos.xy + offs[i];
        float2 ndc = float2(px.x / u.viewport.x * 2.0 - 1.0, 1.0 - px.y / u.viewport.y * 2.0);
        float3 rd = normalize(u.camFwd.xyz + ndc.x * u.params.x * u.params.y * u.camRight.xyz
                                            + ndc.y * u.params.x * u.camUp.xyz);
        float4 c = trace(u.camPos.xyz, rd, u, tex, s);
        c.rgb = 1.0 - exp(-c.rgb * 1.1);   // soft filmic shoulder
        acc += float4(c.rgb * c.a, c.a);   // premultiplied
    }
    return acc * 0.25;
}
"""#
}
