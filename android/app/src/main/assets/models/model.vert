#version 300 es
layout(location=0) in vec3 aPos;
layout(location=1) in vec3 aNormal;
layout(location=2) in vec2 aInfo;
layout(location=3) in float aAcross;
uniform mat3 uTurn;
uniform vec3 uMirror;
uniform vec3 uMiddle;
uniform vec2 uScale;
uniform float uLine;
// 1 / the distance of the eye; 0 = from very far away, nothing gets larger as it comes closer.
uniform float uCloseness;
// The flap of the soft case: angle at its base, its two folds, how far it curls all along; all 0 = off.
uniform vec4 uBend;
// The headphones on a head: how far the hinge moves out, how far the ear cup leans, how flat its cushion is; the last one 1 = ear cup. All 0 = off.
uniform vec4 uWear;
out vec3 vNormal;
out float vAo;
out vec3 vPos;
out float vAcross;
flat out int vPart;
// Lengths along the flap: up the back, one round bend in three pieces, down the front (tools/buds-models/smartcase.h, LONG).
const float FLAP[5] = float[5](8.0, 33.45, 40.2, 33.45, 44.0);
// The sheet stands on its base at the origin, its front to the viewer.
void roll(inout vec3 p, inout vec3 n) {
    vec4 bend = uBend;
    if (bend == vec4(0.0)) return;
    float s = -p.y, t = bend.x, up = 0.0, forward = 0.0, from = 0.0;
    for (int i = 0; i < 5; i++) {
        float k = max((i == 1 ? bend.y : i == 3 ? bend.z : i == 2 ? 0.2 * (bend.y + bend.z) : 0.0) / FLAP[i] + bend.w / 159.1, 1e-4);
        float to = t + k * (i == 4 ? s - from : min(s - from, FLAP[i]));
        up += (sin(to) - sin(t)) / k;
        forward += (cos(t) - cos(to)) / k;
        t = to;
        from += FLAP[i];
        if (s < from) break;
    }
    vec3 along = vec3(0.0, -cos(t), sin(t)), away = vec3(0.0, sin(t), cos(t));
    p = vec3(p.x, -up, forward) + away * p.z;
    n = vec3(n.x, 0.0, 0.0) - along * n.y + away * n.z;
}
// Worn: the headband opens up like a spring, the ear cups lean on their hinges and their cushions get flat on the head side.
const vec4 CUP = vec4(-77.8, 68.1, 0.8794, -0.4761); // a point on the cushion's plane and the way to the head
const vec2 HINGE = vec2(-113.0, 17.0);
const float TOP = -134.0;
void wearing(inout vec3 p, inout vec3 n) {
    vec4 wear = uWear;
    if (wear.xyz == vec3(0.0)) return;
    if (wear.w < 0.5) {
        const float K = 1.6;
        // Straight on below the hinge. The middle stays where it is: there the two halves meet.
        float t = max((p.y - TOP) / (HINGE.y - TOP), 0.0);
        float far = t < 1.0 ? pow(t, K) : 1.0 + K * (t - 1.0);
        float slope = K * pow(min(t, 1.0), K - 1.0) / (HINGE.y - TOP);
        p.x -= wear.x * far * smoothstep(0.0, 24.0, -p.x);
        p.y += 0.22 * wear.x * (1.0 - min(t, 1.0));
        n = normalize(vec3(n.x, n.y + wear.x * slope * n.x, n.z));
        return;
    }
    if (int(aInfo.y + 0.5) == 6) {
        // Across the ear cup, towards the head; the cushion begins at 12 and is 30 thick.
        vec3 across = vec3(CUP.zw, 0.0), from = vec3(CUP.xy, 0.0);
        float s = dot(p - from, across), a = max(s - 12.0, 0.0), thin = 1.0 - wear.z;
        vec3 side = p - from - across * s;
        // What it loses in height goes to the sides, and it sinks into the ear cup a little.
        p = from + side * (1.0 + 0.14 * wear.z * sin(min(a / 30.0, 1.0) * 3.14159)) + across * (s - (a + 9.0) * wear.z);
        float up = dot(n, across);
        n = normalize(n - across * up + across * up / thin);
    }
    float c = cos(wear.y), k = sin(wear.y);
    mat2 lean = mat2(c, k, -k, c);
    p.xy = HINGE + lean * (p.xy - HINGE) - vec2(wear.x, 0.0);
    n.xy = lean * n.xy;
}
void main() {
    vec3 p = aPos / 64.0;
    vec3 n = aNormal;
    wearing(p, n);
    p *= uMirror;
    n *= uMirror;
    roll(p, n);
    p = uTurn * (p - uMiddle);
    n = uTurn * n;
    // The outline: the far side, a little larger.
    p.xy += n.xy / max(length(n.xy), 0.3) * uLine;
    vNormal = n;
    vAo = aInfo.x / 255.0;
    vPart = int(aInfo.y + 0.5);
    vPos = aPos / 64.0;
    vAcross = aAcross / 256.0;
    float w = 1.0 - p.z * uCloseness;
    gl_Position = vec4(p.xy * uScale, -p.z / 400.0 * w, w);
}
