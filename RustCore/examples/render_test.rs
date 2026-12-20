use std::time::Instant;

fn main() {
    let model_path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| "/tmp/test_models/deepseek/DeepSeekNiang_v4/DeepSeekNiang.model3.json".into());
    let out_path = std::env::args()
        .nth(2)
        .unwrap_or_else(|| "/tmp/test_render.png".into());

    let t0 = Instant::now();
    let (rgba, exp_count, mot_count) =
        live2d_core::test_load_and_render(&model_path, 512, 320, 384, 1.05).expect("load & render");
    let elapsed = t0.elapsed();
    println!(
        "Loaded + rendered in {:?} (expressions={}, motion_groups={})",
        elapsed, exp_count, mot_count
    );

    // Unpremultiply for PNG inspection
    let mut straight = vec![0u8; rgba.len()];
    for (src, dst) in rgba.chunks_exact(4).zip(straight.chunks_exact_mut(4)) {
        let a = src[3] as u32;
        if a > 0 {
            dst[0] = ((src[0] as u32 * 255) / a).min(255) as u8;
            dst[1] = ((src[1] as u32 * 255) / a).min(255) as u8;
            dst[2] = ((src[2] as u32 * 255) / a).min(255) as u8;
            dst[3] = src[3];
        }
    }

    let img = image::RgbaImage::from_raw(320, 384, straight).expect("image");
    img.save(&out_path).expect("save png");
    println!("Saved {}", out_path);
}
