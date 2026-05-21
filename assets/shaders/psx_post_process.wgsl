#import bevy_sprite::mesh2d_vertex_output::VertexOutput

struct PsxPostProcessSettings {
    render_resolution: vec2<f32>,
    output_resolution: vec2<f32>,
    time: f32,
    frame: u32,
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
    let q = p3 + dot(p3, p3.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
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
    return textureSample(source_texture, source_sampler, clamp(uv, vec2<f32>(0.0), vec2<f32>(1.0)));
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

@fragment
fn fragment(mesh: VertexOutput) -> @location(0) vec4<f32> {
    let texel = 1.0 / max(settings.render_resolution, vec2<f32>(1.0));
    let uv = clamp(mesh.uv + weave_offset(mesh.uv, texel), vec2<f32>(0.0), vec2<f32>(1.0));
    let base = sample_scene(uv);
    let luma = scene_luma(base.rgb);
    let split = rgb_split_color(uv, texel, luma);
    let graded = add_film_grain(split, uv, luma);

    return vec4<f32>(clamp(graded, vec3<f32>(0.0), vec3<f32>(1.0)), base.a);
}
