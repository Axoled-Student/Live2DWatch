use mocari::{
    core::Matrix44,
    moc3::{Moc3DrawableBlendMode, Moc3DrawableMesh},
    render::common::{ClippingPlan, DrawableInfo, MaskChannel, MaskLayoutMode, draw_order_indices, pack_clipping_layouts},
};

#[derive(Clone)]
pub struct Texture2D {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

impl Texture2D {
    pub fn from_rgba_capped(width: u32, height: u32, rgba: &[u8], max_dim: u32) -> Self {
        if max_dim == 0 || (width <= max_dim && height <= max_dim) {
            return Self {
                width,
                height,
                rgba: rgba.to_vec(),
            };
        }

        let scale = (max_dim as f32 / width.max(height) as f32).min(1.0);
        let dst_w = ((width as f32 * scale).round() as u32).max(1);
        let dst_h = ((height as f32 * scale).round() as u32).max(1);
        let mut out = vec![0u8; (dst_w * dst_h * 4) as usize];

        let src_w = width as usize;
        let src_h = height as usize;
        let x_ratio = width as f32 / dst_w as f32;
        let y_ratio = height as f32 / dst_h as f32;

        // Fast area-box downsampling for crisp lineart without aliasing
        for dy in 0..dst_h as usize {
            let sy0 = ((dy as f32 * y_ratio).floor() as usize).min(src_h - 1);
            let sy1 = (((dy + 1) as f32 * y_ratio).ceil() as usize).clamp(sy0 + 1, src_h);
            for dx in 0..dst_w as usize {
                let sx0 = ((dx as f32 * x_ratio).floor() as usize).min(src_w - 1);
                let sx1 = (((dx + 1) as f32 * x_ratio).ceil() as usize).clamp(sx0 + 1, src_w);

                let mut r_sum: u32 = 0;
                let mut g_sum: u32 = 0;
                let mut b_sum: u32 = 0;
                let mut a_sum: u32 = 0;
                let mut count: u32 = 0;

                for sy in sy0..sy1 {
                    let row = sy * src_w;
                    for sx in sx0..sx1 {
                        let idx = (row + sx) * 4;
                        let a = rgba[idx + 3] as u32;
                        r_sum += rgba[idx] as u32 * a;
                        g_sum += rgba[idx + 1] as u32 * a;
                        b_sum += rgba[idx + 2] as u32 * a;
                        a_sum += a;
                        count += 1;
                    }
                }

                let out_idx = (dy * dst_w as usize + dx) * 4;
                if a_sum > 0 {
                    out[out_idx] = (r_sum / a_sum).min(255) as u8;
                    out[out_idx + 1] = (g_sum / a_sum).min(255) as u8;
                    out[out_idx + 2] = (b_sum / a_sum).min(255) as u8;
                    out[out_idx + 3] = (a_sum / count).min(255) as u8;
                }
            }
        }

        Self {
            width: dst_w,
            height: dst_h,
            rgba: out,
        }
    }

    #[inline(always)]
    fn sample_nearest(&self, u: f32, v: f32) -> [f32; 4] {
        let w = self.width as i32;
        let h = self.height as i32;
        let x = (u.clamp(0.0, 1.0) * (w - 1) as f32 + 0.5) as i32;
        let y = (v.clamp(0.0, 1.0) * (h - 1) as f32 + 0.5) as i32;
        let idx = (y.clamp(0, h - 1) as usize * self.width as usize + x.clamp(0, w - 1) as usize) * 4;
        const INV255: f32 = 1.0 / 255.0;
        [
            self.rgba[idx] as f32 * INV255,
            self.rgba[idx + 1] as f32 * INV255,
            self.rgba[idx + 2] as f32 * INV255,
            self.rgba[idx + 3] as f32 * INV255,
        ]
    }

    #[inline(always)]
    fn sample_bilinear(&self, u: f32, v: f32) -> [f32; 4] {
        let w = self.width as i32;
        let h = self.height as i32;
        let fx = u.clamp(0.0, 1.0) * (w - 1) as f32;
        let fy = v.clamp(0.0, 1.0) * (h - 1) as f32;
        let x0 = fx as i32;
        let y0 = fy as i32;
        let x1 = (x0 + 1).min(w - 1);
        let y1 = (y0 + 1).min(h - 1);
        let tx = fx - x0 as f32;
        let ty = fy - y0 as f32;

        let stride = self.width as usize;
        let i00 = (y0 as usize * stride + x0 as usize) * 4;
        let i10 = (y0 as usize * stride + x1 as usize) * 4;
        let i01 = (y1 as usize * stride + x0 as usize) * 4;
        let i11 = (y1 as usize * stride + x1 as usize) * 4;

        let w00 = (1.0 - tx) * (1.0 - ty);
        let w10 = tx * (1.0 - ty);
        let w01 = (1.0 - tx) * ty;
        let w11 = tx * ty;

        let d = &self.rgba;
        let inv255 = 1.0 / 255.0;
        [
            (d[i00] as f32 * w00 + d[i10] as f32 * w10 + d[i01] as f32 * w01 + d[i11] as f32 * w11) * inv255,
            (d[i00 + 1] as f32 * w00 + d[i10 + 1] as f32 * w10 + d[i01 + 1] as f32 * w01 + d[i11 + 1] as f32 * w11) * inv255,
            (d[i00 + 2] as f32 * w00 + d[i10 + 2] as f32 * w10 + d[i01 + 2] as f32 * w01 + d[i11 + 2] as f32 * w11) * inv255,
            (d[i00 + 3] as f32 * w00 + d[i10 + 3] as f32 * w10 + d[i01 + 3] as f32 * w01 + d[i11 + 3] as f32 * w11) * inv255,
        ]
    }

    #[inline(always)]
    fn sample_alpha_nearest(&self, u: f32, v: f32) -> f32 {
        let w = self.width as i32;
        let h = self.height as i32;
        let x = ((u.clamp(0.0, 1.0) * (w - 1) as f32) + 0.5) as i32;
        let y = ((v.clamp(0.0, 1.0) * (h - 1) as f32) + 0.5) as i32;
        let idx = (y.clamp(0, h - 1) as usize * self.width as usize + x.clamp(0, w - 1) as usize) * 4;
        self.rgba[idx + 3] as f32 * (1.0 / 255.0)
    }
}

#[derive(Clone, Copy)]
struct ScreenVert {
    sx: f32,
    sy: f32,
    u: f32,
    v: f32,
    mu: f32,
    mv: f32,
}

#[derive(Clone)]
struct PreparedClip {
    page: usize,
    channel: usize,
    inverted: bool,
    draw_matrix: [f32; 16],
}

pub struct SoftwareRasterizer {
    mask_size: u32,
    mask_pages: Vec<Vec<u8>>,
    screen_verts: Vec<ScreenVert>,
    clip_lookup: Vec<Option<usize>>,
    prepared_clips: Vec<PreparedClip>,
    drawable_infos: Vec<DrawableInfo>,
}

impl SoftwareRasterizer {
    pub fn new(mask_size: u32) -> Self {
        Self {
            mask_size,
            mask_pages: Vec::new(),
            screen_verts: Vec::with_capacity(512),
            clip_lookup: Vec::new(),
            prepared_clips: Vec::new(),
            drawable_infos: Vec::new(),
        }
    }

    pub fn render(
        &mut self,
        meshes: &[Moc3DrawableMesh],
        textures: &[Texture2D],
        transform: &Matrix44,
        out_rgba: &mut [u8],
        width: u32,
        height: u32,
    ) {
        if width == 0 || height == 0 || out_rgba.len() < (width * height * 4) as usize {
            return;
        }
        out_rgba[..(width * height * 4) as usize].fill(0);

        self.drawable_infos.clear();
        self.drawable_infos.extend(meshes.iter().map(DrawableInfo::from_mesh));

        let order = draw_order_indices(&self.drawable_infos);

        // Prepare clipping masks (supports >36 contexts via multi-page packing)
        self.clip_lookup.clear();
        self.clip_lookup.resize(meshes.len(), None);
        self.prepared_clips.clear();

        let plan = ClippingPlan::from_drawables(&self.drawable_infos);
        let contexts = plan.contexts();
        if !contexts.is_empty() {
            let layouts = pack_clipping_layouts(contexts.len(), MaskLayoutMode::Atlas);
            let page_count = layouts.iter().map(|l| l.texture_index() + 1).max().unwrap_or(0);
            let page_len = (self.mask_size * self.mask_size * 4) as usize;
            if self.mask_pages.len() < page_count {
                self.mask_pages.resize_with(page_count, || vec![0u8; page_len]);
            }
            for page in &mut self.mask_pages[..page_count] {
                page.fill(0);
            }

            for (ctx_idx, (ctx, layout)) in contexts.iter().zip(layouts.iter()).enumerate() {
                // Compute union bounds of clipped drawables
                let mut min_x = f32::INFINITY;
                let mut min_y = f32::INFINITY;
                let mut max_x = f32::NEG_INFINITY;
                let mut max_y = f32::NEG_INFINITY;
                for &d_idx in ctx.drawable_indices() {
                    if let Some(b) = self.drawable_infos.get(d_idx).and_then(|d| d.bounds()) {
                        min_x = min_x.min(b.x());
                        min_y = min_y.min(b.y());
                        max_x = max_x.max(b.x() + b.width());
                        max_y = max_y.max(b.y() + b.height());
                    }
                }
                if !min_x.is_finite() || max_x <= min_x || max_y <= min_y {
                    continue;
                }
                let bw = max_x - min_x;
                let bh = max_y - min_y;
                let margin_x = bw * 0.05;
                let margin_y = bh * 0.05;
                let bx = min_x - margin_x;
                let by = min_y - margin_y;
                let bwidth = bw + margin_x * 2.0;
                let bheight = bh + margin_y * 2.0;

                let lb = layout.bounds();
                let scale_x = lb.width() / bwidth;
                let scale_y = lb.height() / bheight;
                let draw_tx = -bx * scale_x + lb.x();
                let norm_ty = -by * scale_y + lb.y();
                let tex_ty = 1.0 - lb.y() + by * scale_y;

                // matrix_for_draw: maps model (x, y) -> mask texture UV (u, v) where v=0 is top
                let mut draw_m = [0.0f32; 16];
                draw_m[0] = scale_x;
                draw_m[5] = -scale_y;
                draw_m[10] = 1.0;
                draw_m[12] = draw_tx;
                draw_m[13] = tex_ty;
                draw_m[15] = 1.0;

                // matrix_for_mask: maps model (x, y) -> NDC [-1, 1]
                let mut mask_m = [0.0f32; 16];
                mask_m[0] = scale_x * 2.0;
                mask_m[5] = scale_y * 2.0;
                mask_m[10] = 1.0;
                mask_m[12] = draw_tx * 2.0 - 1.0;
                mask_m[13] = norm_ty * 2.0 - 1.0;
                mask_m[15] = 1.0;

                // Base rect in mask pixel coordinates
                let ms = self.mask_size as f32;
                let clip_min_x = (lb.x() * ms).floor().max(0.0) as i32;
                let clip_max_x = ((lb.x() + lb.width()) * ms).ceil().min(ms) as i32 - 1;
                // Note: NDC y in [norm_y0, norm_y1] maps to pixel y = (1 - (ndc_y*0.5 + 0.5)) * ms
                let clip_min_y = ((1.0 - (lb.y() + lb.height())) * ms).floor().max(0.0) as i32;
                let clip_max_y = ((1.0 - lb.y()) * ms).ceil().min(ms) as i32 - 1;

                let channel = match layout.channel() {
                    MaskChannel::Red => 0,
                    MaskChannel::Green => 1,
                    MaskChannel::Blue => 2,
                    MaskChannel::Alpha => 3,
                };
                let page = layout.texture_index();

                // Rasterize each mask drawable into mask_pages[page], channel
                for &mask_drawable_i32 in ctx.masks() {
                    let Ok(mask_idx) = usize::try_from(mask_drawable_i32) else {
                        continue;
                    };
                    let Some(mask_mesh) = meshes.get(mask_idx) else {
                        continue;
                    };
                    let Ok(tex_idx) = usize::try_from(mask_mesh.texture_index()) else {
                        continue;
                    };
                    let Some(tex) = textures.get(tex_idx) else {
                        continue;
                    };
                    self.rasterize_mask_mesh(
                        mask_mesh,
                        tex,
                        &mask_m,
                        page,
                        channel,
                        clip_min_x,
                        clip_min_y,
                        clip_max_x,
                        clip_max_y,
                    );
                }

                let prepared_idx = self.prepared_clips.len();
                self.prepared_clips.push(PreparedClip {
                    page,
                    channel,
                    inverted: ctx.inverted(),
                    draw_matrix: draw_m,
                });
                let _ = ctx_idx;
                for &d_idx in ctx.drawable_indices() {
                    if let Some(slot) = self.clip_lookup.get_mut(d_idx) {
                        *slot = Some(prepared_idx);
                    }
                }
            }
        }

        // Rasterize all visible drawables in sorted draw order
        let m = transform.as_slice();
        let half_w = width as f32 * 0.5;
        let half_h = height as f32 * 0.5;

        for &mesh_idx in &order {
            let mesh = &meshes[mesh_idx];
            let opacity = mesh.opacity();
            if opacity <= 0.001 {
                continue;
            }
            let Ok(tex_idx) = usize::try_from(mesh.texture_index()) else {
                continue;
            };
            let Some(tex) = textures.get(tex_idx) else {
                continue;
            };

            let clip = self.clip_lookup[mesh_idx].map(|i| self.prepared_clips[i].clone());
            self.screen_verts.clear();
            let verts = mesh.vertices();
            self.screen_verts.reserve(verts.len());

            if let Some(ref c) = clip {
                let cm = &c.draw_matrix;
                for v in verts {
                    let [px, py] = v.position();
                    let [u, tv] = v.uv();
                    let ndc_x = m[0] * px + m[4] * py + m[12];
                    let ndc_y = m[1] * px + m[5] * py + m[13];
                    let mu = cm[0] * px + cm[4] * py + cm[12];
                    let mv = cm[1] * px + cm[5] * py + cm[13];
                    self.screen_verts.push(ScreenVert {
                        sx: (ndc_x + 1.0) * half_w,
                        sy: (1.0 - ndc_y) * half_h,
                        u,
                        v: tv,
                        mu,
                        mv,
                    });
                }
            } else {
                for v in verts {
                    let [px, py] = v.position();
                    let [u, tv] = v.uv();
                    let ndc_x = m[0] * px + m[4] * py + m[12];
                    let ndc_y = m[1] * px + m[5] * py + m[13];
                    self.screen_verts.push(ScreenVert {
                        sx: (ndc_x + 1.0) * half_w,
                        sy: (1.0 - ndc_y) * half_h,
                        u,
                        v: tv,
                        mu: 0.0,
                        mv: 0.0,
                    });
                }
            }

            let multiply = mesh.multiply_color();
            let screen = mesh.screen_color();
            let has_color_fx = (multiply[0] - 1.0).abs() > 0.001
                || (multiply[1] - 1.0).abs() > 0.001
                || (multiply[2] - 1.0).abs() > 0.001
                || screen[0].abs() > 0.001
                || screen[1].abs() > 0.001
                || screen[2].abs() > 0.001;
            let blend_mode = mesh.blend_mode();

            let indices = mesh.indices();
            for tri in indices.chunks_exact(3) {
                let i0 = tri[0] as usize;
                let i1 = tri[1] as usize;
                let i2 = tri[2] as usize;
                if i0 >= self.screen_verts.len()
                    || i1 >= self.screen_verts.len()
                    || i2 >= self.screen_verts.len()
                {
                    continue;
                }
                let v0 = self.screen_verts[i0];
                let v1 = self.screen_verts[i1];
                let v2 = self.screen_verts[i2];

                rasterize_triangle(
                    v0,
                    v1,
                    v2,
                    tex,
                    opacity,
                    multiply,
                    screen,
                    has_color_fx,
                    blend_mode,
                    clip.as_ref().map(|c| (&self.mask_pages[c.page][..], self.mask_size, c.channel, c.inverted)),
                    out_rgba,
                    width,
                    height,
                );
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn rasterize_mask_mesh(
        &mut self,
        mesh: &Moc3DrawableMesh,
        tex: &Texture2D,
        mask_m: &[f32; 16],
        page: usize,
        channel: usize,
        clip_min_x: i32,
        clip_min_y: i32,
        clip_max_x: i32,
        clip_max_y: i32,
    ) {
        if clip_max_x < clip_min_x || clip_max_y < clip_min_y {
            return;
        }
        let ms = self.mask_size as f32;
        let half = ms * 0.5;
        let mask_buf = &mut self.mask_pages[page];
        let stride = self.mask_size as usize;

        self.screen_verts.clear();
        for v in mesh.vertices() {
            let [px, py] = v.position();
            let [u, tv] = v.uv();
            let ndc_x = mask_m[0] * px + mask_m[4] * py + mask_m[12];
            let ndc_y = mask_m[1] * px + mask_m[5] * py + mask_m[13];
            self.screen_verts.push(ScreenVert {
                sx: (ndc_x + 1.0) * half,
                sy: (1.0 - ndc_y) * half,
                u,
                v: tv,
                mu: 0.0,
                mv: 0.0,
            });
        }

        for tri in mesh.indices().chunks_exact(3) {
            let i0 = tri[0] as usize;
            let i1 = tri[1] as usize;
            let i2 = tri[2] as usize;
            if i0 >= self.screen_verts.len()
                || i1 >= self.screen_verts.len()
                || i2 >= self.screen_verts.len()
            {
                continue;
            }
            let v0 = self.screen_verts[i0];
            let v1 = self.screen_verts[i1];
            let v2 = self.screen_verts[i2];

            let area = edge_fn(v0.sx, v0.sy, v1.sx, v1.sy, v2.sx, v2.sy);
            if area.abs() < 1e-5 {
                continue;
            }
            let (v1, v2, area) = if area < 0.0 {
                (v2, v1, -area)
            } else {
                (v1, v2, area)
            };
            let inv_area = 1.0 / area;

            let min_x = (v0.sx.min(v1.sx).min(v2.sx).floor() as i32).max(clip_min_x);
            let max_x = (v0.sx.max(v1.sx).max(v2.sx).ceil() as i32).min(clip_max_x);
            let min_y = (v0.sy.min(v1.sy).min(v2.sy).floor() as i32).max(clip_min_y);
            let max_y = (v0.sy.max(v1.sy).max(v2.sy).ceil() as i32).min(clip_max_y);
            if min_x > max_x || min_y > max_y {
                continue;
            }

            for py in min_y..=max_y {
                let fy = py as f32 + 0.5;
                let row_offset = py as usize * stride;
                for px in min_x..=max_x {
                    let fx = px as f32 + 0.5;
                    let w0 = edge_fn(v1.sx, v1.sy, v2.sx, v2.sy, fx, fy);
                    if w0 < 0.0 {
                        continue;
                    }
                    let w1 = edge_fn(v2.sx, v2.sy, v0.sx, v0.sy, fx, fy);
                    if w1 < 0.0 {
                        continue;
                    }
                    let w2 = edge_fn(v0.sx, v0.sy, v1.sx, v1.sy, fx, fy);
                    if w2 < 0.0 {
                        continue;
                    }

                    let b0 = w0 * inv_area;
                    let b1 = w1 * inv_area;
                    let b2 = w2 * inv_area;
                    let u = b0 * v0.u + b1 * v1.u + b2 * v2.u;
                    let v = b0 * v0.v + b1 * v1.v + b2 * v2.v;

                    let a = tex.sample_alpha_nearest(u, v);
                    if a > 0.001 {
                        let idx = (row_offset + px as usize) * 4 + channel;
                        let add = (a * 255.0) as u16;
                        mask_buf[idx] = (mask_buf[idx] as u16 + add).min(255) as u8;
                    }
                }
            }
        }
    }
}

#[inline(always)]
fn edge_fn(ax: f32, ay: f32, bx: f32, by: f32, px: f32, py: f32) -> f32 {
    (px - ax) * (by - ay) - (py - ay) * (bx - ax)
}

#[allow(clippy::too_many_arguments)]
fn rasterize_triangle(
    v0: ScreenVert,
    v1: ScreenVert,
    v2: ScreenVert,
    tex: &Texture2D,
    opacity: f32,
    multiply: [f32; 3],
    screen: [f32; 3],
    has_color_fx: bool,
    blend_mode: Moc3DrawableBlendMode,
    mask: Option<(&[u8], u32, usize, bool)>,
    out_rgba: &mut [u8],
    width: u32,
    height: u32,
) {
    let area = edge_fn(v0.sx, v0.sy, v1.sx, v1.sy, v2.sx, v2.sy);
    if area.abs() < 1e-5 {
        return;
    }
    let (v1, v2, area) = if area < 0.0 {
        (v2, v1, -area)
    } else {
        (v1, v2, area)
    };
    let inv_area = 1.0 / area;

    let min_x = (v0.sx.min(v1.sx).min(v2.sx).floor() as i32).max(0);
    let max_x = (v0.sx.max(v1.sx).max(v2.sx).ceil() as i32).min(width as i32 - 1);
    let min_y = (v0.sy.min(v1.sy).min(v2.sy).floor() as i32).max(0);
    let max_y = (v0.sy.max(v1.sy).max(v2.sy).ceil() as i32).min(height as i32 - 1);
    if min_x > max_x || min_y > max_y {
        return;
    }

    // Edge step deltas
    let a12 = v2.sy - v1.sy;
    let b12 = v1.sx - v2.sx;
    let a20 = v0.sy - v2.sy;
    let b20 = v2.sx - v0.sx;
    let a01 = v1.sy - v0.sy;
    let b01 = v0.sx - v1.sx;

    let start_x = min_x as f32 + 0.5;
    let start_y = min_y as f32 + 0.5;
    let mut w0_row = edge_fn(v1.sx, v1.sy, v2.sx, v2.sy, start_x, start_y);
    let mut w1_row = edge_fn(v2.sx, v2.sy, v0.sx, v0.sy, start_x, start_y);
    let mut w2_row = edge_fn(v0.sx, v0.sy, v1.sx, v1.sy, start_x, start_y);

    let stride = width as usize;

    for py in min_y..=max_y {
        let mut w0 = w0_row;
        let mut w1 = w1_row;
        let mut w2 = w2_row;
        let row_offset = py as usize * stride;

        for px in min_x..=max_x {
            if w0 >= 0.0 && w1 >= 0.0 && w2 >= 0.0 {
                let b0 = w0 * inv_area;
                let b1 = w1 * inv_area;
                let b2 = w2 * inv_area;

                let u = b0 * v0.u + b1 * v1.u + b2 * v2.u;
                let v = b0 * v0.v + b1 * v1.v + b2 * v2.v;

                let sample = if width <= 220 {
                    tex.sample_nearest(u, v)
                } else {
                    tex.sample_bilinear(u, v)
                };
                let mut alpha = sample[3] * opacity;
                if alpha > 0.002 {
                    let mut mask_val = 1.0f32;
                    if let Some((mask_buf, mask_size, channel, inverted)) = mask {
                        let mu = b0 * v0.mu + b1 * v1.mu + b2 * v2.mu;
                        let mv = b0 * v0.mv + b1 * v1.mv + b2 * v2.mv;
                        let mx = ((mu.clamp(0.0, 1.0) * (mask_size - 1) as f32) + 0.5) as usize;
                        let my = ((mv.clamp(0.0, 1.0) * (mask_size - 1) as f32) + 0.5) as usize;
                        let m_idx = (my * mask_size as usize + mx) * 4 + channel;
                        let sampled = mask_buf[m_idx] as f32 * (1.0 / 255.0);
                        mask_val = if inverted { 1.0 - sampled } else { sampled };
                    }

                    if mask_val > 0.002 {
                        let (mut r, mut g, mut b) = (sample[0], sample[1], sample[2]);
                        if has_color_fx {
                            r *= multiply[0];
                            g *= multiply[1];
                            b *= multiply[2];
                            r = r + screen[0] - r * screen[0];
                            g = g + screen[1] - g * screen[1];
                            b = b + screen[2] - b * screen[2];
                        }

                        alpha *= mask_val;
                        let sr = r * alpha;
                        let sg = g * alpha;
                        let sb = b * alpha;

                        let out_idx = (row_offset + px as usize) * 4;
                        let dr = out_rgba[out_idx] as f32 * (1.0 / 255.0);
                        let dg = out_rgba[out_idx + 1] as f32 * (1.0 / 255.0);
                        let db = out_rgba[out_idx + 2] as f32 * (1.0 / 255.0);
                        let da = out_rgba[out_idx + 3] as f32 * (1.0 / 255.0);

                        let (or, og, ob, oa) = match blend_mode {
                            Moc3DrawableBlendMode::Normal => {
                                let inv_a = 1.0 - alpha;
                                (sr + dr * inv_a, sg + dg * inv_a, sb + db * inv_a, alpha + da * inv_a)
                            }
                            Moc3DrawableBlendMode::Additive => {
                                (sr + dr, sg + dg, sb + db, da)
                            }
                            Moc3DrawableBlendMode::Multiplicative => {
                                let inv_a = 1.0 - alpha;
                                (sr * dr + dr * inv_a, sg * dg + dg * inv_a, sb * db + db * inv_a, da)
                            }
                        };

                        out_rgba[out_idx] = (or.clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
                        out_rgba[out_idx + 1] = (og.clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
                        out_rgba[out_idx + 2] = (ob.clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
                        out_rgba[out_idx + 3] = (oa.clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
                    }
                }
            }
            w0 += a12;
            w1 += a20;
            w2 += a01;
        }
        w0_row += b12;
        w1_row += b20;
        w2_row += b01;
    }
}
