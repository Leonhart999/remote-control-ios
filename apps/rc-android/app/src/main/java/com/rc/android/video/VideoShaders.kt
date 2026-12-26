package com.rc.android.video

// External-texture filtering is live when source and viewport scales differ.
// Hub also composites the previous monitor and its transparent glass stage.
internal const val QUAD_VERTEX = """
precision mediump float;
attribute vec2 aPos;
attribute vec2 aTex;
varying highp vec2 vUv;
void main() {
    gl_Position = vec4(aPos, 0.0, 1.0);
    vUv = aTex;
}
"""

internal const val COPY_FRAME = """
#extension GL_OES_EGL_image_external : require
precision mediump float;

uniform samplerExternalOES uTex;
uniform highp mat4 uStMatrix;

varying highp vec2 vUv;

void main() {
    highp vec2 uv = (uStMatrix * vec4(clamp(vUv, vec2(0.001), vec2(0.999)), 0.0, 1.0)).xy;
    gl_FragColor = vec4(texture2D(uTex, uv).rgb, 1.0);
}
"""

internal const val SAMPLE_COLOR = """
#extension GL_OES_EGL_image_external : require
precision mediump float;

uniform samplerExternalOES uTex;
uniform highp mat4 uStMatrix;
uniform vec2 uTexelSize;

varying highp vec2 vUv;

vec3 sampleOes(highp vec2 p) {
    highp vec2 c = clamp(p, vec2(0.001), vec2(0.999));
    highp vec2 uv = (uStMatrix * vec4(c, 0.0, 1.0)).xy;
    return texture2D(uTex, uv).rgb;
}

void main() {
    vec2 q = uTexelSize * 0.25;
    vec3 col = 0.25 * (
        sampleOes(vUv + vec2(-q.x, -q.y)) +
        sampleOes(vUv + vec2( q.x, -q.y)) +
        sampleOes(vUv + vec2(-q.x,  q.y)) +
        sampleOes(vUv + vec2( q.x,  q.y))
    );
    gl_FragColor = vec4(col, 1.0);
}
"""

internal const val VIDEO_VERTEX = """
precision highp float;
attribute vec2 aPos;
attribute vec2 aTex;
varying highp vec2 vScreenUv;
void main() {
    gl_Position = vec4(aPos, 0.0, 1.0);
    // Top-left origin UV matching Android/Compose coordinates
    vScreenUv = vec2(aTex.x, 1.0 - aTex.y);
}
"""

internal const val VIDEO_FRAGMENT = """
#extension GL_OES_EGL_image_external : require
precision mediump float;

const vec3 LUMA_W = vec3(0.2126, 0.7152, 0.0722);

uniform samplerExternalOES uTex;
uniform sampler2D uPrevTex;
uniform highp mat4 uStMatrix;
uniform bool uSimpleSt;
uniform highp vec4 uScaleOffset;
uniform bool uSingleTap;
uniform highp vec2 uViewSize;
uniform highp vec4 uVideoRect; // left, top, width, height in top-left px
uniform float uCornerRadius;
uniform highp vec2 uTexSize;
uniform highp vec2 uPrevTexSize;
uniform float uTexelsPerPx;
uniform float uMix;
uniform float uTrayAlpha;
uniform float uDarkTheme;
uniform float uDensity;

varying highp vec2 vScreenUv;

highp float sdRoundedBox(highp vec2 p, highp vec2 halfSize, highp float r) {
    highp vec2 q = abs(p) - halfSize + vec2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

// Center-cover UV mapping so aspect-ratio morphing never stretches either frame.
highp vec2 coverUv(highp vec2 uv, highp vec2 boxSize, highp vec2 texSize) {
    highp float boxR = boxSize.x / max(boxSize.y, 1.0);
    highp float texR = texSize.x / max(texSize.y, 1.0);
    highp vec2 scale = (boxR > texR) ? vec2(1.0, texR / boxR) : vec2(boxR / texR, 1.0);
    return (uv - vec2(0.5)) * scale + vec2(0.5);
}

vec3 sampleVideo(highp vec2 stNorm) {
    highp vec2 halfTexel = 0.5 / uTexSize;
    highp vec2 clamped = clamp(stNorm, halfTexel, vec2(1.0) - halfTexel);
    highp vec2 uv = uSimpleSt ? clamped * uScaleOffset.xy + uScaleOffset.zw
                             : (uStMatrix * vec4(clamped, 0.0, 1.0)).xy;
    return texture2D(uTex, uv).rgb;
}

vec3 sampleCatmullRomLuma(highp vec2 stNorm) {
    highp vec2 p = stNorm * uTexSize;
    highp vec2 t1 = floor(p - 0.5) + 0.5;
    vec2 f = p - t1;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2;
    highp vec2 t0 = t1 - 1.0;
    highp vec2 t12 = t1 + w2 / w12;
    highp vec2 t3 = t1 + 2.0;

    highp vec2 invSize = 1.0 / uTexSize;
    float yTop = dot(sampleVideo(vec2(t12.x, t0.y) * invSize), LUMA_W);
    float yLeft = dot(sampleVideo(vec2(t0.x, t12.y) * invSize), LUMA_W);
    vec3 base = sampleVideo(t12 * invSize);
    float yMid = dot(base, LUMA_W);
    float yRight = dot(sampleVideo(vec2(t3.x, t12.y) * invSize), LUMA_W);
    float yBot = dot(sampleVideo(vec2(t12.x, t3.y) * invSize), LUMA_W);

    float wt = w12.x * w0.y;
    float wl = w0.x * w12.y;
    float wm = w12.x * w12.y;
    float wr = w3.x * w12.y;
    float wb = w12.x * w3.y;
    float yCr = (yTop * wt + yLeft * wl + yMid * wm + yRight * wr + yBot * wb)
        / (wt + wl + wm + wr + wb);

    float minY = min(yMid, min(min(yTop, yBot), min(yLeft, yRight)));
    float maxY = max(yMid, max(max(yTop, yBot), max(yLeft, yRight)));
    float dY = clamp(yCr, minY, maxY) - yMid;
    float minC = min(base.r, min(base.g, base.b));
    float maxC = max(base.r, max(base.g, base.b));
    dY = clamp(dY, -minC, 1.0 - maxC);
    return base + vec3(dY);
}

vec3 resampleLive(highp vec2 st) {
    if (uSingleTap || abs(uTexelsPerPx - 1.0) <= 0.03) return sampleVideo(st);
    if (uTexelsPerPx < 0.97) return sampleCatmullRomLuma(st);
    if (uTexelsPerPx < 1.5) {
        // The central bilinear tap anchors chroma. Three symmetric surround taps
        // estimate local contrast without a fifth sample or out-of-range halos.
        highp vec2 d = uTexelsPerPx * 0.5 / uTexSize;
        vec3 center = sampleVideo(st);
        float yc = dot(center, LUMA_W);
        float a = dot(sampleVideo(st + vec2(0.0, -d.y)), LUMA_W);
        float b = dot(sampleVideo(st + vec2(0.866*d.x, 0.5*d.y)), LUMA_W);
        float c = dot(sampleVideo(st + vec2(-0.866*d.x, 0.5*d.y)), LUMA_W);
        float y = clamp(yc + 0.35*(yc - (a+b+c)/3.0),
                        min(yc, min(a,min(b,c))), max(yc, max(a,max(b,c))));
        float delta = clamp(y-yc, -min(center.r,min(center.g,center.b)),
                           1.0-max(center.r,max(center.g,center.b)));
        return center + delta;
    }
    if (uTexelsPerPx <= 4.0) {
        highp vec2 d = (uTexelsPerPx < 2.75 ? uTexelsPerPx * 0.25 : 1.0) / uTexSize;
        return 0.25 * (sampleVideo(st + vec2(-d.x,-d.y)) + sampleVideo(st + vec2(d.x,-d.y))
                     + sampleVideo(st + vec2(-d.x, d.y)) + sampleVideo(st + vec2(d.x, d.y)));
    }
    highp vec2 d = 2.0 / uTexSize;
    vec3 sum = vec3(0.0);
    for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) sum += sampleVideo(st + vec2(float(i),float(j))*d);
    }
    return sum / 9.0;
}
"""

internal const val HUB_FRAGMENT = """
void main() {
    highp vec2 px = vScreenUv * uViewSize;
    highp vec2 rectHalf = uVideoRect.zw * 0.5;
    highp vec2 rectCenter = uVideoRect.xy + rectHalf;
    float rad = min(uCornerRadius, min(rectHalf.x, rectHalf.y));
    float d = sdRoundedBox(px - rectCenter, rectHalf, rad);

    vec3 shCol = (uDarkTheme > 0.5) ? vec3(0.0) : vec3(0.07, 0.12, 0.24);
    if (d > 0.75) {
        if (uTrayAlpha <= 0.005) {
            gl_FragColor = vec4(0.0);
            return;
        }
        float sd = sdRoundedBox(px - (rectCenter + vec2(0.0, 3.0 * uDensity)), rectHalf, rad);
        float shStrength = (uDarkTheme > 0.5 ? 0.52 : 0.22) * uTrayAlpha;
        float shA = clamp(exp(-max(sd, 0.0) / (10.0 * uDensity)) * shStrength, 0.0, 1.0);
        gl_FragColor = vec4(shCol * shA, shA);
        return;
    }

    highp vec2 boxUv = (px - uVideoRect.xy) / max(uVideoRect.zw, vec2(1.0));
    vec3 col;
    if (uMix >= 0.998) {
        highp vec2 liveUv = coverUv(boxUv, uVideoRect.zw, uTexSize);
        col = resampleLive(vec2(liveUv.x, 1.0 - liveUv.y));
    } else if (uMix <= 0.002) {
        highp vec2 prevUv = coverUv(boxUv, uVideoRect.zw, uPrevTexSize);
        col = texture2D(uPrevTex, vec2(prevUv.x, 1.0 - prevUv.y)).rgb;
    } else {
        highp vec2 liveUv = coverUv(boxUv, uVideoRect.zw, uTexSize);
        highp vec2 prevUv = coverUv(boxUv, uVideoRect.zw, uPrevTexSize);
        vec3 colNew = resampleLive(vec2(liveUv.x, 1.0 - liveUv.y));
        vec3 colOld = texture2D(uPrevTex, vec2(prevUv.x, 1.0 - prevUv.y)).rgb;
        col = mix(colOld, colNew, uMix);
    }

    // Crisp 0.75dp inner glass rim while floating inside Liquid Glass tray
    if (uTrayAlpha > 0.005) {
        float rimPx = max(0.75 * uDensity, 1.0);
        float rimMask = smoothstep(-rimPx - 0.5, -rimPx + 0.5, d) * (1.0 - smoothstep(-0.5, 0.5, d));
        vec3 rimCol = (uDarkTheme > 0.5) ? vec3(1.0) : vec3(0.06, 0.09, 0.16);
        float rimA = (uDarkTheme > 0.5 ? 0.18 : 0.13) * uTrayAlpha * rimMask;
        col = mix(col, rimCol, rimA);
    }

    float mask = 1.0 - smoothstep(-0.75, 0.75, d);
    float shA = 0.0;
    if (uTrayAlpha > 0.005 && mask < 0.999) {
        float sd = sdRoundedBox(px - (rectCenter + vec2(0.0, 3.0 * uDensity)), rectHalf, rad);
        float shStrength = (uDarkTheme > 0.5 ? 0.52 : 0.22) * uTrayAlpha;
        shA = clamp(exp(-max(sd, 0.0) / (10.0 * uDensity)) * shStrength, 0.0, 1.0);
    }
    float outA = mask + shA * (1.0 - mask);
    vec3 outPremul = col * mask + shCol * shA * (1.0 - mask);
    gl_FragColor = vec4(outPremul, outA);

}
"""

internal const val FULL_FRAGMENT = """
void main() {
    highp vec2 px = vScreenUv * uViewSize;
    vec3 col = vec3(0.0);
    if (all(greaterThanEqual(px, uVideoRect.xy)) && all(lessThanEqual(px, uVideoRect.xy + uVideoRect.zw))) {
        highp vec2 uv = (px - uVideoRect.xy) / uVideoRect.zw;
        col = resampleLive(vec2(uv.x, 1.0 - uv.y));
    }
    gl_FragColor = vec4(col, 1.0);
}
"""
