use bevy::{
    asset::uuid_handle,
    prelude::*,
    render::render_resource::{AsBindGroup, ShaderType},
    shader::ShaderRef,
    sprite_render::Material2d,
};

pub const PSX_POST_PROCESS_SHADER_HANDLE: Handle<Shader> =
    uuid_handle!("8b4b2d36-28b4-45c7-9f1f-57f0af7dd8f9");

#[derive(Asset, TypePath, AsBindGroup, Clone, Debug)]
pub(crate) struct PsxPostProcessMaterial {
    #[uniform(0)]
    pub settings: PsxPostProcessUniform,
    #[texture(1)]
    #[sampler(2)]
    pub source_texture: Handle<Image>,
}

#[derive(ShaderType, Clone, Copy, Debug)]
pub(crate) struct PsxPostProcessUniform {
    pub render_resolution: Vec2,
    pub output_resolution: Vec2,
    pub time: f32,
    pub frame: u32,
    pub fake_floyd_enabled: u32,
    pub fake_floyd_quantize_enabled: u32,
    pub fake_floyd_strength: f32,
    pub fake_floyd_chroma: f32,
    pub fake_floyd_impulse: f32,
    pub grain_enabled: u32,
    pub grain_strength: f32,
    pub grain_shadow_strength: f32,
    pub grain_chroma_strength: f32,
    pub grain_fine_scale: f32,
    pub grain_coarse_scale: f32,
    pub grain_screen_scale: f32,
    pub grain_softness: f32,
    pub rgb_split_enabled: u32,
    pub rgb_split_strength: f32,
    pub rgb_split_edge_bias: f32,
    pub rgb_split_softness: f32,
    pub weave_strength: f32,
}

impl Default for PsxPostProcessUniform {
    fn default() -> Self {
        Self {
            render_resolution: Vec2::new(427.0, 240.0),
            output_resolution: Vec2::new(1280.0, 720.0),
            time: 0.0,
            frame: 0,
            fake_floyd_enabled: 1,
            fake_floyd_quantize_enabled: 1,
            fake_floyd_strength: 0.09,
            fake_floyd_chroma: 0.65,
            fake_floyd_impulse: 0.035,
            grain_enabled: 0,
            grain_strength: 0.055,
            grain_shadow_strength: 0.85,
            grain_chroma_strength: 0.0,
            grain_fine_scale: 1.35,
            grain_coarse_scale: 34.0,
            grain_screen_scale: 1.2,
            grain_softness: 0.45,
            rgb_split_enabled: 0,
            rgb_split_strength: 0.95,
            rgb_split_edge_bias: 0.75,
            rgb_split_softness: 0.7,
            weave_strength: 0.16,
        }
    }
}

impl Material2d for PsxPostProcessMaterial {
    fn fragment_shader() -> ShaderRef {
        PSX_POST_PROCESS_SHADER_HANDLE.into()
    }
}
