/*
 *  compositor_shaders.metal - Fullscreen compositor shaders for 2D framebuffer
 *
 *  (C) 2026 Sierra Burkhart (sierra760)
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  Compositor shaders: guest framebuffer presentation at each Mac depth, and
 *  the SubmitFrame layer pipeline.
 */

#include <metal_stdlib>
using namespace metal;

struct CompositorVertexOut {
    float4 position [[position]];
    float2 texCoord;
};

static inline float3 apply_display_gamma_lut(float3 c,
                                             constant uchar *gamma_lut)
{
    uint3 idx = uint3(round(saturate(c) * 255.0));
    return float3(float(gamma_lut[idx.r])        / 255.0,
                  float(gamma_lut[256u + idx.g]) / 255.0,
                  float(gamma_lut[512u + idx.b]) / 255.0);
}

/*
 *  Fullscreen triangle from vertex_id, no vertex buffer: (-1,-1), (3,-1),
 *  (-1,3) covers clip space. Y is flipped for Metal's top-left texture origin.
 */
vertex CompositorVertexOut compositor_vertex(uint vid [[vertex_id]])
{
    CompositorVertexOut out;

    float2 pos;
    pos.x = (vid == 1) ? 3.0 : -1.0;
    pos.y = (vid == 2) ? 3.0 : -1.0;
    out.position = float4(pos, 0.0, 1.0);

    out.texCoord.x = (pos.x + 1.0) * 0.5;
    out.texCoord.y = (1.0 - pos.y) * 0.5;

    return out;
}

/*
 *  32 bpp. Guest pixels are big-endian ARGB in memory ([A][R][G][B]), and
 *  BGRA8Unorm reads them as .b=A .g=R .r=G .a=B. Swizzle back and force
 *  alpha to 1 (Mac OS leaves the alpha byte 0 for opaque pixels).
 */
fragment float4 compositor_fragment_32bpp(CompositorVertexOut in [[stage_in]],
                                          texture2d<float> tex [[texture(0)]],
                                          sampler samp [[sampler(0)]],
                                          constant uchar *gamma_lut [[buffer(0)]])
{
    float4 s = tex.sample(samp, in.texCoord);
    float3 c = float3(s.g, s.r, s.a);

    return float4(apply_display_gamma_lut(c, gamma_lut), 1.0);
}

/*
 *  1/2/4/8 bpp indexed. R8Uint texture, one byte per texel; sub-8-bit pixels
 *  are packed MSB-first. Looks up the 256-entry RGBA palette. Integer
 *  textures need tex.read(), not sample().
 */
fragment float4 compositor_fragment_indexed(CompositorVertexOut in [[stage_in]],
                                            texture2d<uint, access::read> tex [[texture(0)]],
                                            constant uchar4 *palette [[buffer(0)]],
                                            constant uint &bits_per_pixel [[buffer(1)]],
                                            constant uchar *gamma_lut [[buffer(2)]],
                                            constant uint &pixel_width [[buffer(3)]])
{
    uint px = uint(in.texCoord.x * float(pixel_width));
    uint py = uint(in.texCoord.y * float(tex.get_height()));

    // Clamp to valid range
    px = min(px, pixel_width - 1);
    py = min(py, tex.get_height() - 1);

    uint index = 0;
    if (bits_per_pixel == 8) {
        index = tex.read(uint2(px, py)).r;
    } else if (bits_per_pixel == 4) {
        uint byte_val = tex.read(uint2(px / 2, py)).r;
        index = (px % 2 == 0) ? (byte_val >> 4) : (byte_val & 0xF);
    } else if (bits_per_pixel == 2) {
        uint byte_val = tex.read(uint2(px / 4, py)).r;
        uint shift = (3 - (px % 4)) * 2;
        index = (byte_val >> shift) & 0x3;
    } else if (bits_per_pixel == 1) {
        uint byte_val = tex.read(uint2(px / 8, py)).r;
        index = (byte_val >> (7 - (px % 8))) & 0x1;
    }

    uchar4 color = palette[index];

    return float4(apply_display_gamma_lut(float3(float(color.r),
                                                float(color.g),
                                                float(color.b)) / 255.0,
                                          gamma_lut),
                  1.0);
}

/*
 *  16 bpp: big-endian xRGB1555 in an R16Uint texture, so byte-swap before
 *  extracting channels. Integer textures need tex.read(), not sample().
 */
fragment float4 compositor_fragment_16bpp(CompositorVertexOut in [[stage_in]],
                                          texture2d<uint, access::read> tex [[texture(0)]],
                                          constant uchar *gamma_lut [[buffer(0)]])
{
    uint px = uint(in.texCoord.x * float(tex.get_width()));
    uint py = uint(in.texCoord.y * float(tex.get_height()));

    // Clamp to valid range
    px = min(px, tex.get_width() - 1);
    py = min(py, tex.get_height() - 1);

    uint packed = tex.read(uint2(px, py)).r;

    // Byte-swap big-endian to little-endian
    packed = ((packed & 0xFF) << 8) | ((packed >> 8) & 0xFF);

    // Extract xRGB1555: x R4-R0 G4-G0 B4-B0
    uint R = (packed >> 10) & 0x1F;
    uint G = (packed >> 5) & 0x1F;
    uint B = packed & 0x1F;

    uint3 idx = uint3((R * 255u) / 31u,
                      (G * 255u) / 31u,
                      (B * 255u) / 31u);
    return float4(float(gamma_lut[idx.r])         / 255.0,
                  float(gamma_lut[256u + idx.g])  / 255.0,
                  float(gamma_lut[512u + idx.b])  / 255.0,
                  1.0);
}

/*
 *  SubmitFrame shaders: each CompositeLayer draws a triangle over its
 *  destination viewport and samples its source rect, clamped to texel
 *  centers so linear filtering can't bleed neighbouring texels. All three
 *  blend modes share these; only the pipeline blend state differs.
 */

struct SubmitFrameVOut {
    float4 position [[position]];
    float2 uv;
};

struct SubmitFrameUniform {
    float2 src_origin;
    float2 src_size;
    float2 dst_origin;
    float2 dst_size;
    float  alpha;
    float  _pad[3];
};

static inline float2 submitframe_source_uv(float2 uv,
                                           constant SubmitFrameUniform &u,
                                           uint width, uint height)
{
    float2 pixel = u.src_origin + uv * u.src_size;
    pixel = clamp(pixel, u.src_origin + 0.5,
                         u.src_origin + max(u.src_size - 0.5, float2(0.5)));
    return pixel / float2(width, height);
}

vertex SubmitFrameVOut submitframe_vertex(uint vid [[vertex_id]],
                                         constant SubmitFrameUniform &u [[buffer(0)]])
{
    /* Same fullscreen triangle as compositor_vertex. */
    float2 pos;
    pos.x = (vid == 1) ? 3.0 : -1.0;
    pos.y = (vid == 2) ? 3.0 : -1.0;

    SubmitFrameVOut out;
    out.position = float4(pos, 0.0, 1.0);
    out.uv.x = (pos.x + 1.0) * 0.5;
    out.uv.y = (1.0 - pos.y) * 0.5;
    return out;
}

fragment float4 submitframe_fragment(SubmitFrameVOut in [[stage_in]],
                                    texture2d<float> tex [[texture(0)]],
                                    constant SubmitFrameUniform &u [[buffer(0)]])
{
    constexpr sampler samp(filter::linear, address::clamp_to_edge);
    float2 uv = submitframe_source_uv(in.uv, u, tex.get_width(), tex.get_height());
    float4 c = tex.sample(samp, uv);
    /* Per-layer alpha; ignored by Opaque pipelines, which disable blending. */
    c.a *= u.alpha;
    return c;
}

fragment float4 submitframe_fragment_display_premultiplied(SubmitFrameVOut in [[stage_in]],
                                    texture2d<float> tex [[texture(0)]],
                                    constant SubmitFrameUniform &u [[buffer(0)]],
                                    constant uchar *gamma_lut [[buffer(1)]])
{
    constexpr sampler samp(filter::linear, address::clamp_to_edge);
    float2 uv = submitframe_source_uv(in.uv, u, tex.get_width(), tex.get_height());
    float4 c = tex.sample(samp, uv);
    if (c.a > 0.0) {
        float3 straight_rgb = c.rgb / c.a;
        c.rgb = apply_display_gamma_lut(straight_rgb, gamma_lut) * c.a;
    } else {
        c.rgb = float3(0.0);
    }
    c.rgb *= u.alpha;
    c.a *= u.alpha;
    return c;
}

/*
 *  xBR pixel-art upscaler, the second pass of xBR mode. Reads the decoded
 *  framebuffer (BGRA8Unorm, framebuffer size, display gamma already applied)
 *  and writes the view-sized drawable. `scale` is drawable / framebuffer
 *  size; it sets the width of the blended edge so any scale factor works.
 *
 *  Metal port of Hyllian's xBR-lv2 shader (libretro glsl-shaders,
 *  xbr/shaders/xbr-lv2.glsl), with its defaults: CORNER_C, SMOOTH_TIPS,
 *  small_details off, Lv2 coefficient 2.0, Eq threshold 15.0.
 *
 *  Hyllian's xBR-lv2 Shader
 *
 *  Copyright (C) 2011-2016 Hyllian - sergiogdb@gmail.com
 *
 *  Permission is hereby granted, free of charge, to any person obtaining a copy
 *  of this software and associated documentation files (the "Software"), to deal
 *  in the Software without restriction, including without limitation the rights
 *  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 *  copies of the Software, and to permit persons to whom the Software is
 *  furnished to do so, subject to the following conditions:
 *
 *  The above copyright notice and this permission notice shall be included in
 *  all copies or substantial portions of the Software.
 *
 *  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 *  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 *  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 *  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 *  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 *  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 *  THE SOFTWARE.
 *
 *  Incorporates some of the ideas from SABR shader. Thanks to Joshua Street.
 */

constant float  kXbrEqThreshold = 15.0;
constant float  kXbrLv2Coef     = 2.0;
constant float3 kXbrRgbw        = float3(14.352, 28.176, 5.472);

constant float4 kXbrAo = float4( 1.0, -1.0, -1.0,  1.0);
constant float4 kXbrBo = float4( 1.0,  1.0, -1.0, -1.0);
constant float4 kXbrCo = float4( 1.5,  0.5, -0.5,  0.5);
constant float4 kXbrAx = float4( 1.0, -1.0, -1.0,  1.0);
constant float4 kXbrBx = float4( 0.5,  2.0, -0.5, -2.0);
constant float4 kXbrCx = float4( 1.0,  1.0, -0.5,  0.0);
constant float4 kXbrAy = float4( 1.0, -1.0, -1.0,  1.0);
constant float4 kXbrBy = float4( 2.0,  0.5, -2.0, -0.5);
constant float4 kXbrCy = float4( 2.0,  0.0, -1.0,  0.5);
constant float4 kXbrCi = float4(0.25, 0.25, 0.25, 0.25);

static inline float4 xbr_df(float4 a, float4 b)   { return abs(a - b); }
static inline float4 xbr_diff(float4 a, float4 b) { return select(float4(0.0), float4(1.0), a != b); }
static inline float4 xbr_eq(float4 a, float4 b)   { return step(xbr_df(a, b), float4(kXbrEqThreshold)); }
static inline float4 xbr_neq(float4 a, float4 b)  { return float4(1.0) - xbr_eq(a, b); }

static inline float4 xbr_wd(float4 a, float4 b, float4 c, float4 d,
                            float4 e, float4 f, float4 g, float4 h)
{
    return xbr_df(a, b) + xbr_df(a, c) + xbr_df(d, e) + xbr_df(d, f) + 4.0 * xbr_df(g, h);
}

static inline float xbr_c_df(float3 c1, float3 c2)
{
    float3 d = abs(c1 - c2);
    return d.r + d.g + d.b;
}

static inline float3 xbr_texel(texture2d<float, access::read> tex,
                               int2 base, int2 size, int dx, int dy)
{
    int2 p = clamp(base + int2(dx, dy), int2(0), size - 1);
    return tex.read(uint2(p)).rgb;
}

fragment float4 compositor_fragment_xbr(CompositorVertexOut in [[stage_in]],
                                        texture2d<float, access::read> tex [[texture(0)]],
                                        constant float &scale [[buffer(0)]])
{
    int2 size = int2(tex.get_width(), tex.get_height());
    float2 pos = in.texCoord * float2(size);
    int2 ip = clamp(int2(floor(pos)), int2(0), size - 1);
    float2 fp = fract(pos);

    float3 A1 = xbr_texel(tex, ip, size, -1, -2);
    float3 B1 = xbr_texel(tex, ip, size,  0, -2);
    float3 C1 = xbr_texel(tex, ip, size,  1, -2);
    float3 A  = xbr_texel(tex, ip, size, -1, -1);
    float3 B  = xbr_texel(tex, ip, size,  0, -1);
    float3 C  = xbr_texel(tex, ip, size,  1, -1);
    float3 D  = xbr_texel(tex, ip, size, -1,  0);
    float3 E  = xbr_texel(tex, ip, size,  0,  0);
    float3 F  = xbr_texel(tex, ip, size,  1,  0);
    float3 G  = xbr_texel(tex, ip, size, -1,  1);
    float3 H  = xbr_texel(tex, ip, size,  0,  1);
    float3 I  = xbr_texel(tex, ip, size,  1,  1);
    float3 G5 = xbr_texel(tex, ip, size, -1,  2);
    float3 H5 = xbr_texel(tex, ip, size,  0,  2);
    float3 I5 = xbr_texel(tex, ip, size,  1,  2);
    float3 A0 = xbr_texel(tex, ip, size, -2, -1);
    float3 D0 = xbr_texel(tex, ip, size, -2,  0);
    float3 G0 = xbr_texel(tex, ip, size, -2,  1);
    float3 C4 = xbr_texel(tex, ip, size,  2, -1);
    float3 F4 = xbr_texel(tex, ip, size,  2,  0);
    float3 I4 = xbr_texel(tex, ip, size,  2,  1);

    float4 b = float4(dot(B, kXbrRgbw), dot(D, kXbrRgbw), dot(H, kXbrRgbw), dot(F, kXbrRgbw));
    float4 c = float4(dot(C, kXbrRgbw), dot(A, kXbrRgbw), dot(G, kXbrRgbw), dot(I, kXbrRgbw));
    float4 d = b.yzwx;
    float4 e = float4(dot(E, kXbrRgbw));
    float4 f = b.wxyz;
    float4 g = c.zwxy;
    float4 h = b.zwxy;
    float4 i = c.wxyz;

    float4 i4 = float4(dot(I4, kXbrRgbw), dot(C1, kXbrRgbw), dot(A0, kXbrRgbw), dot(G5, kXbrRgbw));
    float4 i5 = float4(dot(I5, kXbrRgbw), dot(C4, kXbrRgbw), dot(A1, kXbrRgbw), dot(G0, kXbrRgbw));
    float4 h5 = float4(dot(H5, kXbrRgbw), dot(F4, kXbrRgbw), dot(B1, kXbrRgbw), dot(D0, kXbrRgbw));
    float4 f4 = h5.yzwx;

    // Width of the blended edge, in source-pixel units.
    float s = max(scale, 1.0);
    float4 delta   = float4(1.0 / s);
    float4 delta_l = float4(0.5 / s, 1.0 / s, 0.5 / s, 1.0 / s);
    float4 delta_u = delta_l.yxwz;

    // These inequations define the line below which interpolation occurs.
    float4 fx   = kXbrAo * fp.y + kXbrBo * fp.x;
    float4 fx_l = kXbrAx * fp.y + kXbrBx * fp.x;
    float4 fx_u = kXbrAy * fp.y + kXbrBy * fp.x;

    float4 irlv0 = xbr_diff(e, f) * xbr_diff(e, h);
    // CORNER_C
    float4 irlv1 = irlv0 * (xbr_neq(f, b) * xbr_neq(f, c) + xbr_neq(h, d) * xbr_neq(h, g) +
                            xbr_eq(e, i) * (xbr_neq(f, f4) * xbr_neq(f, i4) +
                                            xbr_neq(h, h5) * xbr_neq(h, i5)) +
                            xbr_eq(e, g) + xbr_eq(e, c));

    float4 irlv2l = xbr_diff(e, g) * xbr_diff(d, g);
    float4 irlv2u = xbr_diff(e, c) * xbr_diff(b, c);

    float4 fx45i = saturate((fx   + delta   - kXbrCo - kXbrCi) / (2.0 * delta));
    float4 fx45  = saturate((fx   + delta   - kXbrCo)          / (2.0 * delta));
    float4 fx30  = saturate((fx_l + delta_l - kXbrCx)          / (2.0 * delta_l));
    float4 fx60  = saturate((fx_u + delta_u - kXbrCy)          / (2.0 * delta_u));

    float4 wd1 = xbr_wd(e, c, g, i, h5, f4, h, f);
    float4 wd2 = xbr_wd(h, d, i5, f, i4, b, e, i);

    float4 edri  = step(wd1, wd2) * irlv0;
    float4 edr   = step(wd1 + float4(0.1), wd2) * step(float4(0.5), irlv1);
    float4 edr_l = step(kXbrLv2Coef * xbr_df(f, g), xbr_df(h, c)) * irlv2l * edr;
    float4 edr_u = step(kXbrLv2Coef * xbr_df(h, c), xbr_df(f, g)) * irlv2u * edr;

    fx45  = edr   * fx45;
    fx30  = edr_l * fx30;
    fx60  = edr_u * fx60;
    fx45i = edri  * fx45i;

    float4 px = step(xbr_df(e, f), xbr_df(e, h));

    // SMOOTH_TIPS
    float4 maximos = max(max(fx30, fx60), max(fx45, fx45i));

    float3 res1 = E;
    res1 = mix(res1, mix(H, F, px.x), maximos.x);
    res1 = mix(res1, mix(B, D, px.z), maximos.z);

    float3 res2 = E;
    res2 = mix(res2, mix(F, B, px.y), maximos.y);
    res2 = mix(res2, mix(D, H, px.w), maximos.w);

    float3 res = mix(res1, res2, step(xbr_c_df(E, res1), xbr_c_df(E, res2)));

    return float4(res, 1.0);
}

/*
 *  Sharp bilinear. Equivalent to a nearest-neighbor prescale by the largest
 *  whole-number factor that fits, followed by bilinear for the fractional
 *  rest: texels stay crisp and evenly sized, and only a thin band at each
 *  texel edge is blended. Same formula as libretro's public-domain
 *  sharp-bilinear-simple. `scale` is the output/input scale.
 */
fragment float4 compositor_fragment_sharp_bilinear(CompositorVertexOut in [[stage_in]],
                                                   texture2d<float> tex [[texture(0)]],
                                                   constant float &scale [[buffer(0)]])
{
    constexpr sampler samp(filter::linear, address::clamp_to_edge);
    float2 size = float2(tex.get_width(), tex.get_height());
    float prescale = max(floor(scale), 1.0);

    float2 texel = in.texCoord * size;
    float2 texel_floored = floor(texel);
    float2 center_dist = fract(texel) - 0.5;
    float region_range = 0.5 - 0.5 / prescale;
    float2 f = (center_dist - clamp(center_dist, -region_range, region_range)) * prescale + 0.5;

    return float4(tex.sample(samp, (texel_floored + f) / size).rgb, 1.0);
}
