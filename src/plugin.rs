use bevy::{
    asset::load_internal_asset, pbr::MaterialPlugin, prelude::*, sprite_render::Material2dPlugin,
};

use crate::{
    materials::{
        auto_load_palettes, show_palette_info, update_psx_material_settings, PsxMaterial,
        PsxSettings, PSX_MATERIAL_SHADER_HANDLE,
    },
    palette::PaletteManager,
    post_process::{PsxPostProcessMaterial, PSX_POST_PROCESS_SHADER_HANDLE},
    resources::{PsxPostProcessSettings, PsxRenderSettings, WindowCheckTimer},
    systems::{
        handle_psx_camera_spawn, periodic_window_size_check, setup_psx_render_targets,
        update_aspect_ratio_matching, update_post_process_material, update_render_target_size,
        update_upscale_quad_size,
    },
};

/// Plugin that adds PSX-style low resolution rendering and vertex snapping support to Bevy.
///
/// This plugin sets up a rendering pipeline that:
/// - Renders your 3D scene to a low-resolution texture
/// - Upscales that texture to fill the window
/// - Optionally applies nearest-neighbor filtering for a pixelated look
/// - Automatically disables MSAA for authentic PSX rendering
/// - Automatically applies PSX vertex snapping to all 3D models
///
/// # Example
/// ```ignore
/// use bevy::prelude::*;
/// use bevy_psx::prelude::*;
///
/// App::new()
///     .add_plugins(DefaultPlugins)
///     .add_plugins(PsxCameraPlugin)
///     .run();
/// ```
pub struct PsxCameraPlugin;

impl Plugin for PsxCameraPlugin {
    fn build(&self, app: &mut App) {
        // Load internal shader
        load_internal_asset!(
            app,
            PSX_MATERIAL_SHADER_HANDLE,
            "../assets/shaders/psx_material.wgsl",
            Shader::from_wgsl
        );
        load_internal_asset!(
            app,
            PSX_POST_PROCESS_SHADER_HANDLE,
            "../assets/shaders/psx_post_process.wgsl",
            Shader::from_wgsl
        );

        app.init_resource::<PsxRenderSettings>()
            .init_resource::<PsxPostProcessSettings>()
            .init_resource::<PsxSettings>()
            .init_resource::<PaletteManager>()
            .init_resource::<WindowCheckTimer>()
            .add_plugins(MaterialPlugin::<PsxMaterial>::default())
            .add_plugins(Material2dPlugin::<PsxPostProcessMaterial>::default())
            .add_systems(Startup, (setup_psx_render_targets, auto_load_palettes))
            .add_systems(
                Update,
                (
                    handle_psx_camera_spawn,
                    (update_aspect_ratio_matching, periodic_window_size_check)
                        .before(update_render_target_size),
                    update_render_target_size,
                    update_upscale_quad_size,
                    update_post_process_material,
                    update_psx_material_settings,
                    show_palette_info,
                ),
            );
    }
}
