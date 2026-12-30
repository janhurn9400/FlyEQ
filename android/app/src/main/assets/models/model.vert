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
// The flap of the soft case: angle at its base, its two folds, how far it curls all along; all 0 = off.
uniform vec4 uBend;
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
void main() {
    vec3 p = aPos / 64.0 * uMirror;
    vec3 n = aNormal * uMirror;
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
    gl_Position = vec4(p.xy * uScale, -p.z / 400.0, 1.0);
}
