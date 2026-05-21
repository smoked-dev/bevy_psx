use bevy::{
    camera::visibility::RenderLayers,
    camera::RenderTarget,
    image::ImageSampler,
    prelude::*,
    render::render_resource::{
        Extent3d, TextureDescriptor, TextureDimension, TextureFormat, TextureUsages,
    },
    window::WindowResized,
};

use crate::{
    components::{PsxCamera, PsxCameraConfigured, UpscaleCamera, UpscaleQuad},
    post_process::{PsxPostProcessMaterial, PsxPostProcessUniform},
    resources::{
        PsxPixelSize, PsxPostProcessSettings, PsxRenderSettings, RenderTargetHandle,
        WindowCheckTimer,
    },
};

pub(crate) fn setup_psx_render_targets(
    mut commands: Commands,
    mut images: ResMut<Assets<Image>>,
    mut meshes: ResMut<Assets<Mesh>>,
    mut post_materials: ResMut<Assets<PsxPostProcessMaterial>>,
    psx_settings: Res<PsxRenderSettings>,
    post_settings: Res<PsxPostProcessSettings>,
) {
    // Create a render target texture at PSX resolution
    let size = Extent3d {
        width: psx_settings.render_resolution.x,
        height: psx_settings.render_resolution.y,
        ..default()
    };

    let mut image = Image {
        texture_descriptor: TextureDescriptor {
            label: Some("psx_render_target"),
            size,
            dimension: TextureDimension::D2,
            format: TextureFormat::Bgra8UnormSrgb,
            mip_level_count: 1,
            sample_count: 1,
            usage: TextureUsages::TEXTURE_BINDING
                | TextureUsages::COPY_DST
                | TextureUsages::RENDER_ATTACHMENT,
            view_formats: &[],
        },
        sampler: ImageSampler::nearest(),
        ..default()
    };

    // Fill with data to ensure proper initialization
    image.data = Some(vec![0u8; (size.width * size.height * 4) as usize]);

    // Note: Texture filtering is controlled by the material/sprite settings in Bevy
    // The actual filtering happens during the upscaling phase

    let image_handle = images.add(image);

    // Store the render target handle
    commands.insert_resource(RenderTargetHandle(image_handle.clone()));

    let upscale_layer = RenderLayers::layer(31);

    // Create a camera that renders to the screen
    commands.spawn((
        Camera2d,
        Camera {
            order: 1,
            ..default()
        },
        UpscaleCamera,
        upscale_layer.clone(),
    ));

    let render_size = Vec2::new(
        psx_settings.render_resolution.x as f32,
        psx_settings.render_resolution.y as f32,
    );

    commands.spawn((
        Mesh2d(meshes.add(Rectangle::new(render_size.x, render_size.y))),
        MeshMaterial2d(post_materials.add(PsxPostProcessMaterial {
            settings: post_uniform(&post_settings, render_size, render_size, 0.0, 0),
            source_texture: image_handle,
        })),
        Transform::from_xyz(0.0, 0.0, 0.0),
        UpscaleQuad,
        upscale_layer,
    ));
}

pub(crate) fn handle_psx_camera_spawn(
    mut commands: Commands,
    query: Query<(Entity, &Camera), (With<PsxCamera>, Without<PsxCameraConfigured>)>,
    render_target: Option<Res<RenderTargetHandle>>,
) {
    if let Some(render_target) = render_target {
        for (entity, camera) in query.iter() {
            let mut new_camera = camera.clone();
            new_camera.order = 0;

            commands.entity(entity).insert((
                new_camera,
                RenderTarget::Image(render_target.0.clone().into()),
                PsxCameraConfigured,
                Msaa::Off,
            ));
        }
    }
}

pub(crate) fn update_render_target_size(
    psx_settings: Res<PsxRenderSettings>,
    mut images: ResMut<Assets<Image>>,
    render_target: Option<Res<RenderTargetHandle>>,
    mut meshes: ResMut<Assets<Mesh>>,
    quad_meshes: Query<&Mesh2d, With<UpscaleQuad>>,
) {
    if !psx_settings.is_changed() {
        return;
    }

    if let Some(render_target) = render_target {
        if let Some(image) = images.get_mut(&render_target.0) {
            let new_size = Extent3d {
                width: psx_settings.render_resolution.x,
                height: psx_settings.render_resolution.y,
                depth_or_array_layers: 1,
            };

            image.resize(new_size);
        }

        let render_size = Vec2::new(
            psx_settings.render_resolution.x as f32,
            psx_settings.render_resolution.y as f32,
        );

        for mesh_handle in quad_meshes.iter() {
            if let Some(mesh) = meshes.get_mut(&mesh_handle.0) {
                *mesh = Rectangle::new(render_size.x, render_size.y).into();
            }
        }
    }
}

pub(crate) fn update_aspect_ratio_matching(
    windows: Query<&Window>,
    mut resize_events: MessageReader<WindowResized>,
    mut psx_settings: ResMut<PsxRenderSettings>,
) {
    if psx_settings.pixel_size == PsxPixelSize::Fixed && !psx_settings.aspect_ratio_matching {
        for _ in resize_events.read() {}
        return;
    }

    let mut should_update = false;
    let mut window_size = Vec2::ZERO;

    // Check for window resize events
    for event in resize_events.read() {
        window_size = Vec2::new(event.width, event.height);
        should_update = true;
    }

    // Also check on first frame or when settings change.
    if !should_update && psx_settings.is_changed() {
        if let Ok(window) = windows.single() {
            window_size = Vec2::new(window.width(), window.height());
            if window_size.x > 0.0 && window_size.y > 0.0 {
                should_update = true;
            }
        }
    }

    if should_update && window_size.x > 0.0 && window_size.y > 0.0 {
        apply_window_resolution(window_size, &mut psx_settings);
    }
}

fn apply_window_resolution(window_size: Vec2, psx_settings: &mut PsxRenderSettings) {
    match psx_settings.pixel_size {
        PsxPixelSize::Native | PsxPixelSize::Double => {
            let divisor = match psx_settings.pixel_size {
                PsxPixelSize::Double => 2.0,
                _ => 1.0,
            };
            let new_resolution = UVec2::new(
                ((window_size.x / divisor) as u32).max(1),
                ((window_size.y / divisor) as u32).max(1),
            );
            if new_resolution != psx_settings.render_resolution {
                psx_settings.render_resolution = new_resolution;
            }
        }
        PsxPixelSize::Fixed => {
            if psx_settings.aspect_ratio_matching {
                let window_aspect = window_size.x / window_size.y;
                let base_aspect =
                    psx_settings.base_resolution.x as f32 / psx_settings.base_resolution.y as f32;

                let new_resolution = if window_aspect > base_aspect {
                    UVec2::new(
                        (psx_settings.base_resolution.y as f32 * window_aspect).round() as u32,
                        psx_settings.base_resolution.y,
                    )
                } else {
                    UVec2::new(
                        psx_settings.base_resolution.x,
                        (psx_settings.base_resolution.x as f32 / window_aspect).round() as u32,
                    )
                };

                if new_resolution != psx_settings.render_resolution {
                    psx_settings.render_resolution = new_resolution;
                }
            }
        }
    }
}

pub(crate) fn periodic_window_size_check(
    time: Res<Time>,
    mut timer: ResMut<WindowCheckTimer>,
    windows: Query<&Window>,
    mut psx_settings: ResMut<PsxRenderSettings>,
) {
    timer.0.tick(time.delta());
    if !timer.0.just_finished() {
        return;
    }

    if psx_settings.pixel_size == PsxPixelSize::Fixed && !psx_settings.aspect_ratio_matching {
        return;
    }

    let Ok(window) = windows.single() else {
        return;
    };
    let window_size = Vec2::new(window.width(), window.height());
    if window_size.x <= 0.0 || window_size.y <= 0.0 {
        return;
    }

    apply_window_resolution(window_size, &mut psx_settings);
}

pub(crate) fn update_upscale_quad_size(
    windows: Query<&Window>,
    mut resize_events: MessageReader<WindowResized>,
    mut quad_query: Query<&mut Transform, With<UpscaleQuad>>,
    psx_settings: Res<PsxRenderSettings>,
) {
    let mut update_size = false;
    let mut window_size = Vec2::ZERO;

    // Check for window resize events
    for event in resize_events.read() {
        window_size = Vec2::new(event.width, event.height);
        update_size = true;
    }

    // If no resize event, check window on first frame
    if !update_size {
        if let Ok(window) = windows.single() {
            window_size = Vec2::new(window.width(), window.height());
            if window_size.x > 0.0 && window_size.y > 0.0 {
                update_size = true;
            }
        }
    }

    if update_size && window_size.x > 0.0 && window_size.y > 0.0 {
        // Update the quad to fill the screen
        for mut transform in quad_query.iter_mut() {
            // Calculate the scale needed to fill the window while maintaining aspect ratio
            let render_aspect =
                psx_settings.render_resolution.x as f32 / psx_settings.render_resolution.y as f32;
            let window_aspect = window_size.x / window_size.y;

            let scale = if window_aspect > render_aspect {
                // Window is wider, fit to height
                window_size.y / psx_settings.render_resolution.y as f32
            } else {
                // Window is taller, fit to width
                window_size.x / psx_settings.render_resolution.x as f32
            };

            transform.scale = Vec3::new(scale, scale, 1.0);
        }
    }
}

pub(crate) fn update_post_process_material(
    time: Res<Time>,
    psx_settings: Res<PsxRenderSettings>,
    post_settings: Res<PsxPostProcessSettings>,
    windows: Query<&Window>,
    mut post_materials: ResMut<Assets<PsxPostProcessMaterial>>,
    quad_materials: Query<&MeshMaterial2d<PsxPostProcessMaterial>, With<UpscaleQuad>>,
) {
    let render_size = Vec2::new(
        psx_settings.render_resolution.x as f32,
        psx_settings.render_resolution.y as f32,
    );
    let output_size = windows
        .single()
        .map(|window| {
            Vec2::new(
                window.physical_width() as f32,
                window.physical_height() as f32,
            )
        })
        .unwrap_or(render_size);
    let elapsed = time.elapsed_secs();
    let frame = (elapsed * 60.0).floor() as u32;

    for material_handle in quad_materials.iter() {
        if let Some(material) = post_materials.get_mut(&material_handle.0) {
            material.settings =
                post_uniform(&post_settings, render_size, output_size, elapsed, frame);
        }
    }
}

fn post_uniform(
    settings: &PsxPostProcessSettings,
    render_resolution: Vec2,
    output_resolution: Vec2,
    time: f32,
    frame: u32,
) -> PsxPostProcessUniform {
    PsxPostProcessUniform {
        render_resolution,
        output_resolution,
        time,
        frame,
        fake_floyd_enabled: u32::from(settings.fake_floyd_enabled),
        fake_floyd_quantize_enabled: u32::from(settings.fake_floyd_quantize_enabled),
        fake_floyd_strength: settings.fake_floyd_strength,
        fake_floyd_chroma: settings.fake_floyd_chroma,
        fake_floyd_impulse: settings.fake_floyd_impulse,
        grain_enabled: u32::from(settings.grain_enabled),
        grain_strength: settings.grain_strength,
        grain_shadow_strength: settings.grain_shadow_strength,
        grain_chroma_strength: settings.grain_chroma_strength,
        grain_fine_scale: settings.grain_fine_scale,
        grain_coarse_scale: settings.grain_coarse_scale,
        grain_screen_scale: settings.grain_screen_scale,
        grain_softness: settings.grain_softness,
        rgb_split_enabled: u32::from(settings.rgb_split_enabled),
        rgb_split_strength: settings.rgb_split_strength,
        rgb_split_edge_bias: settings.rgb_split_edge_bias,
        rgb_split_softness: settings.rgb_split_softness,
        weave_strength: settings.weave_strength,
    }
}
