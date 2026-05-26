#import bevy_sprite::mesh2d_vertex_output::VertexOutput

struct PsxPostProcessSettings {
    render_resolution: vec2<f32>,
    output_resolution: vec2<f32>,
    time: f32,
    frame: u32,
    fake_floyd_enabled: u32,
    fake_floyd_quantize_enabled: u32,
    fake_floyd_strength: f32,
    fake_floyd_chroma: f32,
    fake_floyd_impulse: f32,
    grain_enabled: u32,
    grain_strength: f32,
    grain_shadow_strength: f32,
    grain_chroma_strength: f32,
    grain_fine_scale: f32,
    grain_coarse_scale: f32,
    grain_screen_scale: f32,
    grain_softness: f32,
    rgb_split_enabled: u32,
    rgb_split_strength: f32,
    rgb_split_edge_bias: f32,
    rgb_split_softness: f32,
    weave_strength: f32,
};

@group(#{MATERIAL_BIND_GROUP}) @binding(0) var<uniform> settings: PsxPostProcessSettings;
@group(#{MATERIAL_BIND_GROUP}) @binding(1) var source_texture: texture_2d<f32>;
@group(#{MATERIAL_BIND_GROUP}) @binding(2) var source_sampler: sampler;

fn saturate(v: f32) -> f32 {
    return clamp(v, 0.0, 1.0);
}

fn hash12(p: vec2<f32>) -> f32 {
    let p3 = fract(vec3<f32>(p.xyx) * 0.1031);
    let q = p3 + vec3<f32>(dot(p3, p3.yzx + vec3<f32>(33.33)));
    return fract((q.x + q.y) * q.z);
}

fn hash21(pos: vec2<f32>) -> f32 {
    var p3 = fract(vec3<f32>(pos.x, pos.y, pos.x) * vec3<f32>(0.1031, 0.1030, 0.0973));
    p3 = p3 + vec3<f32>(dot(p3, p3.yzx + vec3<f32>(33.33)));
    return fract((p3.x + p3.y) * p3.z);
}

fn screen_noise(screen_pos: vec2<f32>) -> f32 {
    let pixel = floor(screen_pos);
    let noise_a = hash21(pixel);
    let noise_b = hash21(pixel * 1.6180339 + vec2<f32>(19.19, 73.31));
    let noise_c = hash21(vec2<f32>(pixel.y, -pixel.x) * 0.7548777 + vec2<f32>(101.7, 47.2));
    return noise_a * 0.62 + noise_b * 0.27 + noise_c * 0.11 - 0.5;
}

fn animated_screen_noise(screen_pos: vec2<f32>, channel_offset: f32) -> f32 {
    let dither_frame = floor(settings.time * 12.0) + channel_offset;
    return screen_noise(screen_pos + vec2<f32>(dither_frame * 113.0, dither_frame * 251.0));
}

fn fake_floyd_noise(screen_pos: vec2<f32>, channel_offset: f32) -> f32 {
    let pixel = floor(screen_pos);

    let center = animated_screen_noise(pixel, channel_offset);
    let right = animated_screen_noise(pixel + vec2<f32>(1.0, 0.0), channel_offset);
    let down_left = animated_screen_noise(pixel + vec2<f32>(-1.0, 1.0), channel_offset);
    let down = animated_screen_noise(pixel + vec2<f32>(0.0, 1.0), channel_offset);
    let down_right = animated_screen_noise(pixel + vec2<f32>(1.0, 1.0), channel_offset);

    let fs_error = right * (7.0 / 16.0)
        + down_left * (3.0 / 16.0)
        + down * (5.0 / 16.0)
        + down_right * (1.0 / 16.0);

    let dither_frame = floor(settings.time * 12.0);
    let impulse_seed = hash21(pixel + vec2<f32>(channel_offset * 31.0, dither_frame * 97.0));
    var impulse = 0.0;
    if (impulse_seed > 1.0 - settings.fake_floyd_impulse) {
        impulse = select(-0.75, 0.75, hash21(pixel + vec2<f32>(91.7, channel_offset)) > 0.5);
    }

    return center * 0.55 + fs_error * 1.25 + impulse;
}

fn value_noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = hash12(i);
    let b = hash12(i + vec2<f32>(1.0, 0.0));
    let c = hash12(i + vec2<f32>(0.0, 1.0));
    let d = hash12(i + vec2<f32>(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

fn scene_luma(color: vec3<f32>) -> f32 {
    return dot(color, vec3<f32>(0.299, 0.587, 0.114));
}

fn sample_scene(uv: vec2<f32>) -> vec4<f32> {
    let clamped_uv = clamp(uv, vec2<f32>(0.0), vec2<f32>(1.0));
    let source_size = max(settings.render_resolution, vec2<f32>(1.0));

    let source_x = clamped_uv.x * source_size.x - 0.5;
    let x0 = floor(source_x);
    let x1 = x0 + 1.0;
    let x_mix = clamp(source_x - x0, 0.0, 1.0);

    let source_y = floor(clamped_uv.y * source_size.y);
    let y = i32(clamp(source_y, 0.0, source_size.y - 1.0));
    let ix0 = i32(clamp(x0, 0.0, source_size.x - 1.0));
    let ix1 = i32(clamp(x1, 0.0, source_size.x - 1.0));

    let left = textureLoad(source_texture, vec2<i32>(ix0, y), 0);
    let right = textureLoad(source_texture, vec2<i32>(ix1, y), 0);
    return mix(left, right, x_mix);
}

fn display_scale() -> f32 {
    let ratio = settings.output_resolution / max(settings.render_resolution, vec2<f32>(1.0));
    return clamp(max(ratio.x, ratio.y), 1.0, 4.0);
}

fn contrast_edge_mask(uv: vec2<f32>, texel: vec2<f32>, center_luma: f32) -> f32 {
    let luma_x0 = scene_luma(sample_scene(uv - vec2<f32>(texel.x, 0.0)).rgb);
    let luma_x1 = scene_luma(sample_scene(uv + vec2<f32>(texel.x, 0.0)).rgb);
    let luma_y0 = scene_luma(sample_scene(uv - vec2<f32>(0.0, texel.y)).rgb);
    let luma_y1 = scene_luma(sample_scene(uv + vec2<f32>(0.0, texel.y)).rgb);
    let local_delta = max(max(abs(center_luma - luma_x0), abs(center_luma - luma_x1)), max(abs(center_luma - luma_y0), abs(center_luma - luma_y1)));
    return smoothstep(0.06, 0.24, local_delta);
}

fn screen_edge_mask(uv: vec2<f32>) -> f32 {
    let aspect = max(settings.render_resolution.x / max(settings.render_resolution.y, 1.0), 1.0);
    let centered = (uv - vec2<f32>(0.5)) * vec2<f32>(aspect, 1.0);
    return smoothstep(0.36, 0.82, length(centered));
}

fn weave_offset(uv: vec2<f32>, texel: vec2<f32>) -> vec2<f32> {
    let frame_phase = floor(settings.time * 24.0);
    let frame_jitter = vec2<f32>(
        hash12(vec2<f32>(frame_phase, 17.0)) - 0.5,
        hash12(vec2<f32>(frame_phase, 91.0)) - 0.5
    );
    let line_weave = sin(settings.time * 5.7 + uv.y * 21.0) * 0.35;
    return (frame_jitter + vec2<f32>(line_weave, 0.0)) * texel * settings.weave_strength;
}

fn rgb_split_color(uv: vec2<f32>, texel: vec2<f32>, base_luma: f32) -> vec3<f32> {
    if (settings.rgb_split_enabled == 0u || settings.rgb_split_strength <= 0.0) {
        return sample_scene(uv).rgb;
    }

    let edge = contrast_edge_mask(uv, texel, base_luma);
    let highlight = smoothstep(0.62, 0.96, base_luma);
    let screen_edge = screen_edge_mask(uv);
    let bias = saturate(edge + highlight * 0.45 + screen_edge * settings.rgb_split_edge_bias);
    let amount_px = settings.rgb_split_strength * display_scale() * mix(0.18, 1.55, bias);
    let radial = normalize((uv - vec2<f32>(0.5)) * vec2<f32>(1.35, 1.0) + vec2<f32>(0.0001, 0.0001));
    let diagonal = normalize(radial + vec2<f32>(0.55, -0.25));
    let offset = diagonal * texel * amount_px;
    let tangent = vec2<f32>(-diagonal.y, diagonal.x);
    let soft_px = settings.rgb_split_softness * display_scale() * mix(0.35, 1.45, bias);
    let red_blur = tangent * texel * soft_px;
    let blue_blur = tangent * texel * soft_px * 1.45;

    // True channel split with softened red/blue taps: reads closer to optical compositing bleed
    // than a razor-clean chromatic aberration pass, without requiring generated mipmaps.
    let red_uv = uv + offset;
    let blue_uv = uv - offset * 0.82 + vec2<f32>(offset.y, -offset.x) * 0.12;
    let red = (
        sample_scene(red_uv).r * 2.0
        + sample_scene(red_uv + red_blur).r
        + sample_scene(red_uv - red_blur).r
    ) * 0.25;
    let green = sample_scene(uv - offset * 0.22).g;
    let blue = (
        sample_scene(blue_uv).b * 2.0
        + sample_scene(blue_uv + blue_blur).b
        + sample_scene(blue_uv - blue_blur).b
        + sample_scene(blue_uv + diagonal * texel * soft_px * 0.75).b
        + sample_scene(blue_uv - diagonal * texel * soft_px * 0.75).b
    ) * 0.16666667;
    return vec3<f32>(red, green, blue);
}

fn add_film_grain(color: vec3<f32>, uv: vec2<f32>, luma: f32) -> vec3<f32> {
    if (settings.grain_enabled == 0u || settings.grain_strength <= 0.0) {
        return color;
    }

    let frame_phase = floor(settings.time * 18.0);
    let output_pixel = uv * settings.output_resolution;
    let grain_pixel = output_pixel / max(settings.grain_screen_scale, 0.25);
    let fine_scale = max(settings.grain_fine_scale, 0.5);
    let fine_cell = floor(grain_pixel / fine_scale);

    let fine = vec3<f32>(
        hash12(fine_cell + vec2<f32>(frame_phase * 1.37, 11.1)),
        hash12(fine_cell + vec2<f32>(frame_phase * 1.73, 47.7)),
        hash12(fine_cell + vec2<f32>(frame_phase * 2.11, 83.3))
    ) - vec3<f32>(0.5);

    let coarse_scale = max(settings.grain_coarse_scale, 1.0);
    let coarse = vec3<f32>(
        value_noise(uv * coarse_scale + vec2<f32>(settings.time * 0.47, frame_phase * 0.071)),
        value_noise(uv * coarse_scale * 0.82 + vec2<f32>(13.5, settings.time * -0.33)),
        value_noise(uv * coarse_scale * 1.11 + vec2<f32>(settings.time * 0.28, 39.7))
    ) - vec3<f32>(0.5);

    let soft_scale = max(coarse_scale * 1.75, 1.0);
    let soft = vec3<f32>(
        value_noise(uv * soft_scale + vec2<f32>(settings.time * -0.21, frame_phase * 0.037)),
        value_noise(uv * soft_scale * 0.92 + vec2<f32>(29.0, settings.time * 0.19)),
        value_noise(uv * soft_scale * 1.08 + vec2<f32>(settings.time * -0.16, 67.0))
    ) - vec3<f32>(0.5);

    // Shadows and lower mids take most of the colored grain; bright sky/clouds stay cleaner.
    let shadow_mask = pow(1.0 - smoothstep(0.08, 0.74, luma), 1.25);
    let highlight_clean = smoothstep(0.58, 0.94, luma);
    let grain_mask = mix(0.28, 1.0 + settings.grain_shadow_strength, shadow_mask) * (1.0 - highlight_clean * 0.72);
    let chroma_mask = shadow_mask * (1.0 - highlight_clean * 0.88);

    let cyan_shadow_bias = vec3<f32>(0.82, 1.12, 1.32);
    let fine_grain = fine * settings.grain_strength * grain_mask * (1.0 - settings.grain_softness * 0.35);
    let soft_grain = soft * settings.grain_strength * settings.grain_softness * grain_mask * vec3<f32>(0.7, 0.92, 1.1);
    let chroma_grain = coarse * cyan_shadow_bias * settings.grain_chroma_strength * chroma_mask;

    return color + fine_grain + soft_grain + chroma_grain;
}

fn add_fake_floyd(color: vec3<f32>, uv: vec2<f32>, luma: f32) -> vec3<f32> {
    if (settings.fake_floyd_enabled == 0u || settings.fake_floyd_strength <= 0.0) {
        return color;
    }

    let screen_pos = uv * settings.render_resolution;
    let chroma_noise = vec3<f32>(
        fake_floyd_noise(screen_pos, 0.0),
        fake_floyd_noise(screen_pos, 11.0),
        fake_floyd_noise(screen_pos, 23.0)
    );
    let luma_noise = fake_floyd_noise(screen_pos, 37.0);

    // Concentrate most of the crunchy quantization in shadows and mids. Bright areas
    // keep a little sparkle but avoid turning into full-frame static.
    let shadow_mask = pow(1.0 - smoothstep(0.18, 0.88, luma), 0.85);
    let mid_mask = 1.0 - abs(luma - 0.5) * 1.2;
    let intensity = mix(0.32, 1.0, max(shadow_mask, saturate(mid_mask)));
    let dither = mix(vec3<f32>(luma_noise), chroma_noise, vec3<f32>(settings.fake_floyd_chroma))
        * settings.fake_floyd_strength
        * intensity;

    if (settings.fake_floyd_quantize_enabled > 0u) {
        let rgb565_levels = vec3<f32>(31.0, 63.0, 31.0);
        let threshold = dither * 10.0;
        let quantized = floor(clamp(color, vec3<f32>(0.0), vec3<f32>(1.0)) * rgb565_levels + vec3<f32>(0.5) + threshold) / rgb565_levels;
        return clamp(quantized, vec3<f32>(0.0), vec3<f32>(1.0));
    }

    return color + dither;
}

@fragment
fn fragment(mesh: VertexOutput) -> @location(0) vec4<f32> {
    let texel = 1.0 / max(settings.render_resolution, vec2<f32>(1.0));
    let uv = clamp(mesh.uv + weave_offset(mesh.uv, texel), vec2<f32>(0.0), vec2<f32>(1.0));
    let base = sample_scene(uv);
    let luma = scene_luma(base.rgb);
    let split = rgb_split_color(uv, texel, luma);
    let dithered = add_fake_floyd(split, uv, luma);
    let graded = add_film_grain(dithered, uv, scene_luma(dithered));

    return vec4<f32>(clamp(graded, vec3<f32>(0.0), vec3<f32>(1.0)), base.a);
}
