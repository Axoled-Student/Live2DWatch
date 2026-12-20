mod rasterizer;

use std::{
    ffi::{CStr, c_char},
    path::PathBuf,
    sync::Arc,
};

use mocari::{
    Breath, BreathParameter, EyeBlink, LookAt, ModelAnimator, MotionPlayer, MotionPriority,
    assets::{RuntimeModel, load_model_runtime},
    core::Matrix44,
    expression::load_expression,
    json::{Expression3, Motion3, MotionReference},
    motion::load_motion,
};
use rasterizer::{SoftwareRasterizer, Texture2D};

#[derive(Clone, Copy)]
struct ModelBounds {
    min_x: f32,
    min_y: f32,
    max_x: f32,
    max_y: f32,
}

impl ModelBounds {
    fn from_meshes(meshes: &[mocari::moc3::Moc3DrawableMesh]) -> Self {
        let mut min_x = f32::INFINITY;
        let mut min_y = f32::INFINITY;
        let mut max_x = f32::NEG_INFINITY;
        let mut max_y = f32::NEG_INFINITY;
        for mesh in meshes {
            if mesh.opacity() <= 0.01 {
                continue;
            }
            for v in mesh.vertices() {
                let [x, y] = v.position();
                if x.is_finite() && y.is_finite() {
                    min_x = min_x.min(x);
                    min_y = min_y.min(y);
                    max_x = max_x.max(x);
                    max_y = max_y.max(y);
                }
            }
        }
        if !min_x.is_finite() || max_x <= min_x || max_y <= min_y {
            Self {
                min_x: -1.0,
                min_y: -1.0,
                max_x: 1.0,
                max_y: 1.0,
            }
        } else {
            Self {
                min_x,
                min_y,
                max_x,
                max_y,
            }
        }
    }

    fn width(self) -> f32 {
        (self.max_x - self.min_x).max(0.001)
    }

    fn height(self) -> f32 {
        (self.max_y - self.min_y).max(0.001)
    }

    fn center_x(self) -> f32 {
        (self.min_x + self.max_x) * 0.5
    }

    fn center_y(self) -> f32 {
        (self.min_y + self.max_y) * 0.5
    }
}

struct LoadedExpression {
    name: String,
    data: Expression3,
}

struct LoadedMotionGroup {
    name: String,
    items: Vec<(Arc<Motion3>, MotionReference)>,
}

pub struct Live2DHandle {
    model: RuntimeModel,
    textures: Vec<Texture2D>,
    animator: ModelAnimator,
    rasterizer: SoftwareRasterizer,
    bounds: ModelBounds,
    expressions: Vec<LoadedExpression>,
    active_expressions: Vec<(usize, mocari::ExpressionPlayer)>,
    motion_groups: Vec<LoadedMotionGroup>,
    idle_group_idx: Option<usize>,
    auto_idle: bool,

    // Interactive state
    time: f32,
    look_target: [f32; 2],
    tilt: [f32; 2],
    tilt_smooth: [f32; 2],
    pat_energy: f32,
    pat_phase: f32,
    tap_bounce: f32,
    tap_bounce_vel: f32,
    tap_side: f32,
    shake_energy: f32,
    mood_id: u32,
    mood_blend: f32,
    rng_state: u64,
}

impl Live2DHandle {
    fn load(model3_path: &str, max_texture_dim: u32) -> Result<Self, String> {
        let path = PathBuf::from(model3_path);
        let mut model = load_model_runtime(&path).map_err(|e| format!("{e}"))?;
        let model_dir = path.parent().map(PathBuf::from).unwrap_or_default();

        // Cap textures to keep Watch RAM low
        let tex_count = model.textures().len();
        let effective_cap = if max_texture_dim > 0 {
            if tex_count > 6 {
                max_texture_dim.min(512)
            } else {
                max_texture_dim
            }
        } else {
            0
        };
        let textures: Vec<Texture2D> = model
            .textures()
            .iter()
            .map(|t| Texture2D::from_rgba_capped(t.width(), t.height(), t.rgba(), effective_cap))
            .collect();

        // Load expressions
        let mut expressions = Vec::new();
        for exp_ref in model.runtime().model().expressions() {
            let exp_path = model_dir.join(exp_ref.file());
            if let Ok(data) = load_expression(&exp_path) {
                expressions.push(LoadedExpression {
                    name: exp_ref.name().to_string(),
                    data,
                });
            }
        }

        // Load motions
        let mut motion_groups = Vec::new();
        let mut idle_group_idx = None;
        for (group_name, refs) in model.runtime().model().motions() {
            let mut items = Vec::new();
            for mref in refs {
                let mpath = model_dir.join(mref.file());
                if let Ok(motion) = load_motion(&mpath) {
                    items.push((Arc::new(motion), mref.clone()));
                }
            }
            if !items.is_empty() {
                if group_name.eq_ignore_ascii_case("idle") {
                    idle_group_idx = Some(motion_groups.len());
                }
                motion_groups.push(LoadedMotionGroup {
                    name: group_name.clone(),
                    items,
                });
            }
        }

        // Setup animator with natural breathing, blinking, and expressive LookAt
        let mut look_at = LookAt::default();
        look_at.set_response(10.0);
        look_at.set_bindings(vec![
            ("ParamAngleX".into(), [28.0, 0.0]),
            ("ParamAngleY".into(), [0.0, 24.0]),
            ("ParamAngleZ".into(), [-10.0, 0.0]),
            ("ParamBodyAngleX".into(), [8.0, 0.0]),
            ("ParamBodyAngleY".into(), [0.0, 6.0]),
            ("ParamEyeBallX".into(), [1.0, 0.0]),
            ("ParamEyeBallY".into(), [0.0, 1.0]),
        ]);

        let breath = Breath::new(vec![
            BreathParameter::new("ParamBreath", 0.5, 0.5, 3.2, 1.0),
            BreathParameter::new("ParamAngleX", 0.0, 4.0, 6.5, 0.4),
            BreathParameter::new("ParamAngleY", 0.0, 2.5, 5.1, 0.4),
            BreathParameter::new("ParamAngleZ", 0.0, 3.0, 7.8, 0.4),
            BreathParameter::new("ParamBodyAngleX", 0.0, 2.5, 8.2, 0.35),
        ]);

        let mut animator = ModelAnimator {
            eye_blink: Some(EyeBlink::new(3.6, 0.09, 0.05, 0.14)),
            breath: Some(breath),
            look_at: Some(look_at),
            ..ModelAnimator::default()
        };

        // Run one initial tick & stabilize physics to get accurate bounds
        model.runtime_mut().stabilize_physics();
        let _ = animator.update(model.runtime_mut(), 0.016);
        let bounds = ModelBounds::from_meshes(model.runtime().meshes());

        let mask_size = if max_texture_dim > 0 && max_texture_dim <= 512 {
            128
        } else {
            256
        };
        let mut handle = Self {
            model,
            textures,
            animator,
            rasterizer: SoftwareRasterizer::new(mask_size),
            bounds,
            expressions,
            active_expressions: Vec::new(),
            motion_groups,
            idle_group_idx,
            auto_idle: true,
            time: 0.0,
            look_target: [0.0, 0.0],
            tilt: [0.0, 0.0],
            tilt_smooth: [0.0, 0.0],
            pat_energy: 0.0,
            pat_phase: 0.0,
            tap_bounce: 0.0,
            tap_bounce_vel: 0.0,
            tap_side: 1.0,
            shake_energy: 0.0,
            mood_id: 0,
            mood_blend: 0.0,
            rng_state: 0x9E37_79B9_7F4A_7C15,
        };

        // Start idle motion if available
        if let Some(idx) = handle.idle_group_idx {
            handle.play_motion_group_internal(idx, MotionPriority::Idle, true);
        }

        Ok(handle)
    }

    fn next_rand(&mut self) -> usize {
        self.rng_state = self
            .rng_state
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        (self.rng_state >> 33) as usize
    }

    fn play_motion_group_internal(
        &mut self,
        group_index: usize,
        priority: MotionPriority,
        looping: bool,
    ) -> bool {
        let count = self.motion_groups.get(group_index).map_or(0, |g| g.items.len());
        if count == 0 {
            return false;
        }
        let pick = self.next_rand() % count;
        let (motion, mref) = &self.motion_groups[group_index].items[pick];
        let mut player = MotionPlayer::from_shared(Arc::clone(motion));
        player.apply_reference(mref);
        if !looping {
            // Ensure one-shot motions finish cleanly
            let mut one_shot = MotionPlayer::new_once((**motion).clone());
            one_shot.apply_reference(mref);
            return self.animator.motions.play(one_shot, priority).is_some();
        }
        self.animator.motions.play(player, priority).is_some()
    }

    fn update(&mut self, dt_raw: f32) {
        let dt = dt_raw.clamp(0.001, 0.08);
        self.time += dt;

        // Smooth wrist tilt
        let tilt_alpha = 1.0 - (-8.0 * dt).exp();
        self.tilt_smooth[0] += (self.tilt[0] - self.tilt_smooth[0]) * tilt_alpha;
        self.tilt_smooth[1] += (self.tilt[1] - self.tilt_smooth[1]) * tilt_alpha;

        // Spring physics for tap bounce
        let spring_k = 180.0;
        let damping = 12.0;
        let acc = -spring_k * self.tap_bounce - damping * self.tap_bounce_vel;
        self.tap_bounce_vel += acc * dt;
        self.tap_bounce += self.tap_bounce_vel * dt;
        if self.tap_bounce.abs() < 0.001 && self.tap_bounce_vel.abs() < 0.001 {
            self.tap_bounce = 0.0;
            self.tap_bounce_vel = 0.0;
        }

        // Decay head pat & shake energies
        self.pat_energy = (self.pat_energy - dt * 0.65).max(0.0);
        if self.pat_energy > 0.01 {
            self.pat_phase += dt * 7.5;
        }
        self.shake_energy = (self.shake_energy - dt * 0.7).max(0.0);

        // Smooth mood blend
        let target_mood = if self.mood_id == 0 { 0.0 } else { 1.0 };
        self.mood_blend += (target_mood - self.mood_blend) * (1.0 - (-7.0 * dt).exp());

        // Combine look target + wrist tilt
        let combined_x = (self.look_target[0] + self.tilt_smooth[0] * 0.85).clamp(-1.0, 1.0);
        let combined_y = (self.look_target[1] + self.tilt_smooth[1] * 0.7).clamp(-1.0, 1.0);
        if let Some(look) = &mut self.animator.look_at {
            look.set_target(combined_x, combined_y);
        }

        // Auto-restart idle motion when no motion is playing
        if self.auto_idle && self.animator.motions.is_empty() {
            if let Some(idx) = self.idle_group_idx {
                self.play_motion_group_internal(idx, MotionPriority::Idle, true);
            }
        }

        // Apply procedural interaction overrides before ModelAnimator runs physics!
        let rt = self.model.runtime_mut();
        rt.clear_parameter_overrides();

        // Accumulate interactive deltas
        let mut add_angle_x = 0.0f32;
        let mut add_angle_y = 0.0f32;
        let mut add_angle_z = self.tilt_smooth[0] * 14.0;
        let mut add_body_x = self.tilt_smooth[0] * 6.0;
        let mut add_body_z = self.tilt_smooth[0] * 7.0;
        let mut cheek: Option<f32> = None;
        let mut eye_smile: Option<f32> = None;
        let mut eye_l_open: Option<f32> = None;
        let mut eye_r_open: Option<f32> = None;
        let mut mouth_open: Option<f32> = None;
        let mut mouth_form: Option<f32> = None;

        // Tap bounce
        if self.tap_bounce.abs() > 0.001 {
            add_angle_y += self.tap_bounce * 18.0;
            add_angle_z += self.tap_bounce * 14.0 * self.tap_side;
            add_body_z += self.tap_bounce * 8.0 * self.tap_side;
            mouth_open = Some((self.tap_bounce.abs() * 0.65).clamp(0.0, 0.8));
        }

        // Head pat (squint happy eyes, gentle sway, blush!)
        if self.pat_energy > 0.01 {
            let e = self.pat_energy.clamp(0.0, 1.0);
            add_angle_z += self.pat_phase.sin() * 14.0 * e;
            add_angle_y -= 6.0 * e;
            add_body_z += self.pat_phase.sin() * 5.0 * e;
            cheek = Some(e);
            eye_smile = Some(e);
            eye_l_open = Some(1.0 - 0.65 * e);
            eye_r_open = Some(1.0 - 0.65 * e);
            mouth_form = Some(e);
        }

        // Shake dizzy wobble
        if self.shake_energy > 0.01 {
            let e = self.shake_energy.clamp(0.0, 1.0);
            let w = (self.time * 18.0).sin();
            add_angle_x += w * 26.0 * e;
            add_angle_z += (self.time * 14.0).cos() * 20.0 * e;
            add_body_x += w * 10.0 * e;
            mouth_open = Some((0.7 * e).max(mouth_open.unwrap_or(0.0)));
        }

        // Procedural moods (work on ANY Cubism model!)
        if self.mood_blend > 0.01 {
            let b = self.mood_blend;
            match self.mood_id {
                1 => {
                    // Happy
                    eye_smile = Some(b.max(eye_smile.unwrap_or(0.0)));
                    mouth_form = Some(b);
                    mouth_open = Some(0.35 * b);
                }
                2 => {
                    // Blush / Shy
                    cheek = Some(b.max(cheek.unwrap_or(0.0)));
                    add_angle_y -= 8.0 * b;
                    add_angle_z += 8.0 * b;
                    mouth_form = Some(-0.2 * b);
                }
                3 => {
                    // Surprised
                    eye_l_open = Some(1.2);
                    eye_r_open = Some(1.2);
                    mouth_open = Some(0.85 * b);
                    mouth_form = Some(-0.3 * b);
                }
                4 => {
                    // Wink
                    eye_l_open = Some(1.0 - b);
                    eye_r_open = Some(1.0);
                    eye_smile = Some(0.8 * b);
                    mouth_form = Some(0.8 * b);
                    add_angle_z -= 10.0 * b;
                }
                5 => {
                    // Sleepy
                    eye_l_open = Some(1.0 - 0.72 * b);
                    eye_r_open = Some(1.0 - 0.72 * b);
                    add_angle_y -= 10.0 * b;
                    add_angle_z += 12.0 * b;
                }
                6 => {
                    // OwO (wide sparkling eyes, cute happy mouth, blush, bouncy tilt!)
                    eye_l_open = Some(1.35);
                    eye_r_open = Some(1.35);
                    eye_smile = Some(0.55 * b);
                    cheek = Some(b.max(cheek.unwrap_or(0.0)));
                    mouth_form = Some(b);
                    mouth_open = Some(0.52 * b);
                    add_angle_z += (self.time * 4.5).sin() * 9.0 * b;
                    add_angle_y += (self.time * 4.5).cos().abs() * 5.0 * b;
                    add_body_z += (self.time * 4.5).sin() * 4.0 * b;
                }
                _ => {}
            }
        }

        // Note: Mocari's ModelAnimator::update calls reset_parameters, motions, blink, expressions,
        // breath, look_at, then apply_parameter_overrides, then apply_physics, pose, update_meshes.
        // We set overrides only for parameters actively driven by interaction/moods so normal
        // breathing/motions aren't clobbered when idle.
        if let Some(v) = cheek {
            rt.set_parameter_override("ParamCheek", v);
        }
        if let Some(v) = eye_smile {
            rt.set_parameter_override("ParamEyeLSmile", v);
            rt.set_parameter_override("ParamEyeRSmile", v);
        }
        if let Some(v) = eye_l_open {
            rt.set_parameter_override("ParamEyeLOpen", v);
        }
        if let Some(v) = eye_r_open {
            rt.set_parameter_override("ParamEyeROpen", v);
        }
        if let Some(v) = mouth_open {
            rt.set_parameter_override("ParamMouthOpenY", v);
        }
        if let Some(v) = mouth_form {
            rt.set_parameter_override("ParamMouthForm", v);
        }

        // Apply additive head/body impulses cleanly via animator step + physics
        let _ = self.animator.update(rt, dt);

        // Apply stacked user-toggled expressions (outfits, accessories, faces from model's own .exp3.json files)
        let mut needs_mesh_update = false;
        let mut needs_extra_physics = false;
        if !self.active_expressions.is_empty() {
            for (_, player) in &mut self.active_expressions {
                player.tick(dt);
                player.apply(rt);
            }
            needs_mesh_update = true;
        }

        if add_angle_x.abs() > 0.01
            || add_angle_y.abs() > 0.01
            || add_angle_z.abs() > 0.01
            || add_body_x.abs() > 0.01
            || add_body_z.abs() > 0.01
        {
            add_param(rt, "ParamAngleX", add_angle_x);
            add_param(rt, "ParamAngleY", add_angle_y);
            add_param(rt, "ParamAngleZ", add_angle_z);
            add_param(rt, "ParamBodyAngleX", add_body_x);
            add_param(rt, "ParamBodyAngleZ", add_body_z);
            needs_mesh_update = true;
            needs_extra_physics = true;
        }

        if needs_extra_physics {
            rt.apply_physics(dt * 0.5);
        }
        if needs_mesh_update {
            let _ = rt.update_meshes();
        }
    }

    fn build_transform(
        &self,
        width: u32,
        height: u32,
        scale: f32,
        offset_x: f32,
        offset_y: f32,
    ) -> Matrix44 {
        let aspect = (width as f32 / height.max(1) as f32).max(0.01);
        let view_fill = 1.92 * scale.clamp(0.4, 3.5);
        let fit_x = (view_fill * aspect) / self.bounds.width().max(1e-4);
        let fit_y = view_fill / self.bounds.height().max(1e-4);
        let scale_y = fit_x.min(fit_y);
        let scale_x = scale_y / aspect;

        let mut matrix = Matrix44::identity();
        matrix.scale(scale_x, scale_y);
        matrix.translate(
            -self.bounds.center_x() * scale_x + offset_x,
            -self.bounds.center_y() * scale_y + offset_y,
        );
        matrix
    }

    fn render(
        &mut self,
        out_rgba: &mut [u8],
        width: u32,
        height: u32,
        scale: f32,
        offset_x: f32,
        offset_y: f32,
    ) {
        let transform = self.build_transform(width, height, scale, offset_x, offset_y);
        self.rasterizer.render(
            self.model.runtime().meshes(),
            &self.textures,
            &transform,
            out_rgba,
            width,
            height,
        );
    }

    fn trigger_tap(&mut self, norm_x: f32, norm_y: f32) {
        self.tap_side = if norm_x >= 0.0 { 1.0 } else { -1.0 };
        self.tap_bounce_vel = 14.0;
        if let Some(blink) = &mut self.animator.eye_blink {
            blink.trigger();
        }
        // Try to play a non-idle motion!
        self.play_random_non_idle_motion();
        let _ = norm_y;
    }

    fn play_random_non_idle_motion(&mut self) -> bool {
        let candidates: Vec<usize> = self
            .motion_groups
            .iter()
            .enumerate()
            .filter(|(i, _)| Some(*i) != self.idle_group_idx)
            .map(|(i, _)| i)
            .collect();
        if candidates.is_empty() {
            if let Some(idle) = self.idle_group_idx {
                return self.play_motion_group_internal(idle, MotionPriority::Normal, false);
            }
            return false;
        }
        let pick = candidates[self.next_rand() % candidates.len()];
        self.play_motion_group_internal(pick, MotionPriority::Normal, false)
    }
}

fn add_param(rt: &mut mocari::ModelRuntime, id: &str, delta: f32) {
    if delta.abs() < 1e-4 {
        return;
    }
    if let Some(cur) = rt.parameter_value(id) {
        rt.set_parameter(id, cur + delta);
    }
}

fn write_c_string(src: &str, buf: *mut c_char, buf_len: usize) -> usize {
    if buf.is_null() || buf_len == 0 {
        return src.len();
    }
    let bytes = src.as_bytes();
    let copy_len = bytes.len().min(buf_len - 1);
    unsafe {
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), buf as *mut u8, copy_len);
        *(buf.add(copy_len)) = 0;
    }
    copy_len
}

// ── Public Rust helper for CLI test example ───────────────────────────────────

pub fn test_load_and_render(
    model3_path: &str,
    max_texture_dim: u32,
    width: u32,
    height: u32,
    scale: f32,
) -> Result<(Vec<u8>, usize, usize), String> {
    let mut handle = Live2DHandle::load(model3_path, max_texture_dim)?;
    handle.update(0.016);
    handle.update(0.016);
    let mut rgba = vec![0u8; (width * height * 4) as usize];
    handle.render(&mut rgba, width, height, scale, 0.0, 0.0);
    Ok((rgba, handle.expressions.len(), handle.motion_groups.len()))
}

// ── C FFI ─────────────────────────────────────────────────────────────────────

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_load_model(
    model3_json_path: *const c_char,
    max_texture_dim: u32,
    err_buf: *mut c_char,
    err_buf_len: usize,
) -> *mut Live2DHandle {
    if model3_json_path.is_null() {
        write_c_string("null path", err_buf, err_buf_len);
        return std::ptr::null_mut();
    }
    let c_str = unsafe { CStr::from_ptr(model3_json_path) };
    let Ok(path_str) = c_str.to_str() else {
        write_c_string("invalid utf-8 path", err_buf, err_buf_len);
        return std::ptr::null_mut();
    };
    match Live2DHandle::load(path_str, max_texture_dim) {
        Ok(handle) => Box::into_raw(Box::new(handle)),
        Err(err) => {
            write_c_string(&err, err_buf, err_buf_len);
            std::ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_destroy(handle: *mut Live2DHandle) {
    if !handle.is_null() {
        unsafe {
            drop(Box::from_raw(handle));
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_update(handle: *mut Live2DHandle, dt: f32) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.update(dt);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_render(
    handle: *mut Live2DHandle,
    out_rgba: *mut u8,
    width: u32,
    height: u32,
    scale: f32,
    offset_x: f32,
    offset_y: f32,
) {
    if handle.is_null() || out_rgba.is_null() || width == 0 || height == 0 {
        return;
    }
    let h = unsafe { &mut *handle };
    let len = (width as usize).saturating_mul(height as usize).saturating_mul(4);
    let slice = unsafe { std::slice::from_raw_parts_mut(out_rgba, len) };
    h.render(slice, width, height, scale, offset_x, offset_y);
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_set_look_at(handle: *mut Live2DHandle, x: f32, y: f32) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.look_target = [x.clamp(-1.0, 1.0), y.clamp(-1.0, 1.0)];
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_set_tilt(handle: *mut Live2DHandle, roll: f32, pitch: f32) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.tilt = [roll.clamp(-1.0, 1.0), pitch.clamp(-1.0, 1.0)];
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_trigger_tap(handle: *mut Live2DHandle, norm_x: f32, norm_y: f32) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.trigger_tap(norm_x, norm_y);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_trigger_head_pat(handle: *mut Live2DHandle, intensity: f32) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.pat_energy = (h.pat_energy + intensity.clamp(0.1, 1.0)).min(1.3);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_trigger_shake(handle: *mut Live2DHandle) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.shake_energy = 1.4;
        h.tap_bounce_vel = 16.0;
        h.play_random_non_idle_motion();
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_trigger_blink(handle: *mut Live2DHandle) {
    if let Some(h) = unsafe { handle.as_mut() } {
        if let Some(blink) = &mut h.animator.eye_blink {
            blink.trigger();
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_set_auto_idle(handle: *mut Live2DHandle, enabled: bool) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.auto_idle = enabled;
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_set_mood(handle: *mut Live2DHandle, mood_id: u32) {
    if let Some(h) = unsafe { handle.as_mut() } {
        h.mood_id = mood_id;
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_expression_count(handle: *const Live2DHandle) -> u32 {
    unsafe { handle.as_ref() }.map_or(0, |h| h.expressions.len() as u32)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_expression_name(
    handle: *const Live2DHandle,
    index: u32,
    buf: *mut c_char,
    buf_len: usize,
) -> usize {
    let Some(h) = (unsafe { handle.as_ref() }) else {
        return 0;
    };
    let Some(exp) = h.expressions.get(index as usize) else {
        return 0;
    };
    write_c_string(&exp.name, buf, buf_len)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_set_expression(handle: *mut Live2DHandle, index: i32) -> bool {
    let Some(h) = (unsafe { handle.as_mut() }) else {
        return false;
    };
    h.active_expressions.clear();
    if index < 0 {
        h.animator.expressions.stop_all();
        return true;
    }
    let Some(exp) = h.expressions.get(index as usize) else {
        return false;
    };
    h.animator.expressions.play(exp.data.clone());
    true
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_toggle_expression(handle: *mut Live2DHandle, index: i32) -> bool {
    let Some(h) = (unsafe { handle.as_mut() }) else {
        return false;
    };
    h.animator.expressions.stop_all();
    if index < 0 {
        h.active_expressions.clear();
        return false;
    }
    let idx = index as usize;
    if let Some(pos) = h.active_expressions.iter().position(|(i, _)| *i == idx) {
        h.active_expressions.remove(pos);
        return false;
    }
    let Some(exp) = h.expressions.get(idx) else {
        return false;
    };
    h.active_expressions
        .push((idx, mocari::ExpressionPlayer::new(exp.data.clone())));
    true
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_motion_group_count(handle: *const Live2DHandle) -> u32 {
    unsafe { handle.as_ref() }.map_or(0, |h| h.motion_groups.len() as u32)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_motion_group_name(
    handle: *const Live2DHandle,
    index: u32,
    buf: *mut c_char,
    buf_len: usize,
) -> usize {
    let Some(h) = (unsafe { handle.as_ref() }) else {
        return 0;
    };
    let Some(group) = h.motion_groups.get(index as usize) else {
        return 0;
    };
    write_c_string(&group.name, buf, buf_len)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_play_motion_group(
    handle: *mut Live2DHandle,
    group_index: u32,
) -> bool {
    let Some(h) = (unsafe { handle.as_mut() }) else {
        return false;
    };
    h.play_motion_group_internal(group_index as usize, MotionPriority::Force, false)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_play_random_motion(handle: *mut Live2DHandle) -> bool {
    let Some(h) = (unsafe { handle.as_mut() }) else {
        return false;
    };
    h.play_random_non_idle_motion()
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn live2d_hit_test(
    handle: *const Live2DHandle,
    norm_x: f32,
    norm_y: f32,
    scale: f32,
    offset_x: f32,
    offset_y: f32,
    buf: *mut c_char,
    buf_len: usize,
) -> usize {
    let Some(h) = (unsafe { handle.as_ref() }) else {
        return 0;
    };
    let transform = h.build_transform(100, 100, scale, offset_x, offset_y);
    let Some(inv) = transform.inverse() else {
        return 0;
    };
    let m = inv.as_slice();
    let mx = m[0] * norm_x + m[4] * norm_y + m[12];
    let my = m[1] * norm_x + m[5] * norm_y + m[13];
    if let Some(hit) = h.model.runtime().hit_test(mx, my) {
        write_c_string(hit.name(), buf, buf_len)
    } else {
        0
    }
}
