use bevy::prelude::*;

/// Controls how each PSX pixel maps to screen pixels.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum PsxPixelSize {
    /// Don't track window size. Use manual `render_resolution` or `aspect_ratio_matching`.
    Fixed,
    /// 1:1 — render at full window resolution.
    Native,
    /// 2:2 — each PSX pixel maps to 2×2 screen pixels (window / 2).
    #[default]
    Double,
}

/// Settings for PSX-style rendering.
///
/// This resource controls how the PSX camera renders the scene.
/// You can modify these settings at runtime to change the rendering behavior.
///
/// # Example
/// ```ignore
/// fn configure_psx(mut settings: ResMut<PsxRenderSettings>) {
///     // Set to authentic PSX resolution
///     settings.render_resolution = UVec2::new(320, 240);
///
///     // Enable pixelated look
///     settings.pixelated = true;
/// }
/// ```
#[derive(Resource, Debug, Clone)]
pub struct PsxRenderSettings {
    /// The internal render resolution.
    ///
    /// This is the resolution at which the 3D scene will be rendered before being upscaled.
    /// When aspect ratio matching is enabled, this will be automatically adjusted based on
    /// the window aspect ratio and the base resolution.
    /// Common retro console resolutions:
    /// - PSX: 320x240
    /// - PS2: 512x448
    /// - N64: 320x240
    /// - SNES: 256x224
    pub render_resolution: UVec2,

    /// The base resolution used for aspect ratio calculations.
    ///
    /// This represents the "reference" resolution (typically 4:3 PSX resolution like 320x240).
    /// When aspect ratio matching is enabled, one dimension of this resolution is kept constant
    /// while the other is adjusted to match the window's aspect ratio.
    pub base_resolution: UVec2,

    /// Whether to automatically adjust render resolution to match window aspect ratio.
    ///
    /// When enabled:
    /// - If window is wider than base aspect ratio: keeps height constant, adjusts width
    /// - If window is taller than base aspect ratio: keeps width constant, adjusts height
    /// - Maintains low resolution aesthetic while preventing stretching
    ///
    /// Ignored when `pixel_size` is `Native` or `Double`.
    pub aspect_ratio_matching: bool,

    /// Whether to use nearest neighbor filtering for pixelated look.
    ///
    /// - `true`: Uses nearest neighbor filtering for sharp, pixelated edges (authentic retro look)
    /// - `false`: Uses linear filtering for smoother upscaling
    pub pixelated: bool,

    /// Controls how PSX pixels map to screen pixels.
    ///
    /// - `Double`: render resolution = window / 2 (2×2 screen pixels per PSX pixel)
    /// - `Native`: render resolution = window (1×1 screen pixels per PSX pixel)
    /// - `Fixed`: don't track window size; use `render_resolution` / `aspect_ratio_matching`
    ///
    /// When set to `Native` or `Double`, `aspect_ratio_matching` is ignored.
    pub pixel_size: PsxPixelSize,
}

impl Default for PsxRenderSettings {
    /// Creates default PSX render settings with aspect ratio matching enabled.
    /// Base resolution is classic PSX 4:3 (320x240), but render resolution starts
    /// at 16:9 equivalent (427x240) and will adjust based on window aspect ratio.
    fn default() -> Self {
        Self {
            render_resolution: UVec2::new(427, 240), // Will be adjusted by aspect ratio matching
            base_resolution: UVec2::new(320, 240),   // Classic PSX 4:3 resolution
            aspect_ratio_matching: true,             // Enabled by default
            pixelated: true,
            pixel_size: PsxPixelSize::Double,
        }
    }
}

/// Controls the final render-to-texture post process.
///
/// Defaults target a visible but restrained dirty-telecine print: colored grain in
/// darker values, a small RGB split on contrast, and barely-there image weave.
#[derive(Resource, Debug, Clone)]
pub struct PsxPostProcessSettings {
    pub fake_floyd_enabled: bool,
    pub fake_floyd_quantize_enabled: bool,
    pub fake_floyd_strength: f32,
    pub fake_floyd_chroma: f32,
    pub fake_floyd_impulse: f32,
    pub grain_enabled: bool,
    pub grain_strength: f32,
    pub grain_shadow_strength: f32,
    pub grain_chroma_strength: f32,
    pub grain_fine_scale: f32,
    pub grain_coarse_scale: f32,
    pub grain_screen_scale: f32,
    pub grain_softness: f32,
    pub rgb_split_enabled: bool,
    pub rgb_split_strength: f32,
    pub rgb_split_edge_bias: f32,
    pub rgb_split_softness: f32,
    pub weave_strength: f32,
}

impl Default for PsxPostProcessSettings {
    fn default() -> Self {
        Self {
            fake_floyd_enabled: true,
            fake_floyd_quantize_enabled: false,
            fake_floyd_strength: 0.055,
            fake_floyd_chroma: 0.2,
            fake_floyd_impulse: 0.018,
            grain_enabled: false,
            grain_strength: 0.055,
            grain_shadow_strength: 0.85,
            grain_chroma_strength: 0.0,
            grain_fine_scale: 1.35,
            grain_coarse_scale: 34.0,
            grain_screen_scale: 1.2,
            grain_softness: 0.45,
            rgb_split_enabled: false,
            rgb_split_strength: 0.95,
            rgb_split_edge_bias: 0.75,
            rgb_split_softness: 0.7,
            weave_strength: 0.16,
        }
    }
}

/// Internal resource to hold the render target image handle
#[derive(Resource, Clone)]
pub(crate) struct RenderTargetHandle(pub(crate) Handle<Image>);

/// Timer used to periodically verify the render resolution matches the window,
/// catching any resize events that change detection may have missed (common on WASM).
#[derive(Resource)]
pub(crate) struct WindowCheckTimer(pub(crate) Timer);

impl Default for WindowCheckTimer {
    fn default() -> Self {
        Self(Timer::from_seconds(0.5, TimerMode::Repeating))
    }
}
