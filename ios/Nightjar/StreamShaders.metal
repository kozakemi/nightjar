#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 texCoord;
};

struct VideoUniforms {
    float2 scale;
    float2 texelSize;
    float sharpness;
    int colorSpace; // 0 = Rec.709, 1 = Rec.2020
    int fullRange;
};

vertex VertexOut videoVertex(uint vid [[vertex_id]], constant VideoUniforms &u [[buffer(0)]]) {
    const float2 pos[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    const float2 uv[4] = {
        float2(0.0, 1.0),
        float2(1.0, 1.0),
        float2(0.0, 0.0),
        float2(1.0, 0.0)
    };
    VertexOut out;
    out.position = float4(pos[vid] * u.scale, 0.0, 1.0);
    out.texCoord = uv[vid];
    return out;
}

static inline float3 yuvToRgb(float y, float2 cbcr, int colorSpace, int fullRange) {
    if (fullRange == 0) {
        y = (y - 16.0 / 255.0) * (255.0 / 219.0);
        cbcr = (cbcr - 128.0 / 255.0) * (255.0 / 224.0);
    } else {
        cbcr = cbcr - 0.5;
    }
    float3 rgb;
    if (colorSpace == 1) {
        rgb.r = y + 1.4746 * cbcr.y;
        rgb.g = y - 0.16455 * cbcr.x - 0.57135 * cbcr.y;
        rgb.b = y + 1.8814 * cbcr.x;
    } else {
        rgb.r = y + 1.5748 * cbcr.y;
        rgb.g = y - 0.1873 * cbcr.x - 0.4681 * cbcr.y;
        rgb.b = y + 1.8556 * cbcr.x;
    }
    return saturate(rgb);
}

fragment float4 videoFragment(
    VertexOut in [[stage_in]],
    texture2d<float> yTex [[texture(0)]],
    texture2d<float> cbcrTex [[texture(1)]],
    constant VideoUniforms &u [[buffer(0)]]
) {
    constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    float y = yTex.sample(s, in.texCoord).r;
    float2 cbcr = cbcrTex.sample(s, in.texCoord).rg;

    // Contrast-adaptive luma sharpening when enabled.
    if (u.sharpness > 0.001) {
        float n = yTex.sample(s, in.texCoord + float2(0.0, -u.texelSize.y)).r;
        float sVal = yTex.sample(s, in.texCoord + float2(0.0, u.texelSize.y)).r;
        float w = yTex.sample(s, in.texCoord + float2(-u.texelSize.x, 0.0)).r;
        float e = yTex.sample(s, in.texCoord + float2(u.texelSize.x, 0.0)).r;
        float mn = min(y, min(min(n, sVal), min(w, e)));
        float mx = max(y, max(max(n, sVal), max(w, e)));
        float amp = clamp(min(mn, 1.0 - mx) / max(mx, 0.001), 0.0, 1.0);
        float weight = -amp * u.sharpness * 0.25;
        y = clamp((y + (n + sVal + w + e) * weight) / (1.0 + 4.0 * weight), 0.0, 1.0);
    }

    return float4(yuvToRgb(y, cbcr, u.colorSpace, u.fullRange), 1.0);
}
