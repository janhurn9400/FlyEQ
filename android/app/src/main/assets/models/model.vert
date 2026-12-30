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
out vec3 vNormal;
out float vAo;
out vec3 vPos;
out float vAcross;
flat out int vPart;
void main() {
    vec3 p = uTurn * ((aPos / 64.0) * uMirror - uMiddle);
    vec3 n = uTurn * (aNormal * uMirror);
    // The outline: the far side, a little larger.
    p.xy += n.xy / max(length(n.xy), 0.001) * uLine;
    vNormal = n;
    vAo = aInfo.x / 255.0;
    vPart = int(aInfo.y + 0.5);
    vPos = aPos / 64.0;
    vAcross = aAcross / 256.0;
    gl_Position = vec4(p.xy * uScale, -p.z / 400.0, 1.0);
}
