//! PNG de una hoja exportada: RGB de 8 bits (la hoja es opaca: el alfa se descarta) con compresión rápida.
//! Reemplaza al codificador de `package:image` (lib/data/export_raster.dart, `opaquePng`).

use std::slice;

/// Arma el PNG de `w` x `h` píxeles RGBA (`rgba` de `w * h * 4` bytes). Devuelve un búfer de Rust con el PNG y deja su
/// largo en `out_len`; se libera con [vc_free_buf]. null si los datos no sirven.
#[no_mangle]
pub unsafe extern "C" fn vc_png_opaque(rgba: *const u8, w: u32, h: u32, out_len: *mut usize) -> *mut u8 {
    if rgba.is_null() || out_len.is_null() || w == 0 || h == 0 {
        return std::ptr::null_mut();
    }
    let Some(n) = (w as usize).checked_mul(h as usize).and_then(|p| p.checked_mul(4)) else {
        return std::ptr::null_mut();
    };
    let src = slice::from_raw_parts(rgba, n);
    let mut rgb = Vec::with_capacity(n / 4 * 3);
    for px in src.chunks_exact(4) {
        rgb.extend_from_slice(&px[..3]);
    }
    let Some(png) = encode(&rgb, w, h) else {
        return std::ptr::null_mut();
    };
    let mut png = png.into_boxed_slice();
    *out_len = png.len();
    let p = png.as_mut_ptr();
    std::mem::forget(png);
    p
}

/// Libera un búfer de [vc_png_opaque] (null no hace nada).
#[no_mangle]
pub unsafe extern "C" fn vc_free_buf(p: *mut u8, len: usize) {
    if !p.is_null() {
        drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(p, len)));
    }
}

fn encode(rgb: &[u8], w: u32, h: u32) -> Option<Vec<u8>> {
    let mut out = Vec::new();
    let mut e = png::Encoder::new(&mut out, w, h);
    e.set_color(png::ColorType::Rgb);
    e.set_depth(png::BitDepth::Eight);
    e.set_compression(png::Compression::Fast);
    e.set_filter(png::Filter::Adaptive);
    let mut wr = e.write_header().ok()?;
    wr.write_image_data(rgb).ok()?;
    wr.finish().ok()?;
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn png_valido_con_los_mismos_pixeles() {
        let (w, h) = (37u32, 21u32);
        let rgba: Vec<u8> = (0..w * h * 4).map(|i| if i % 4 == 3 { 255 } else { (i * 7 % 251) as u8 }).collect();
        unsafe {
            let mut n = 0usize;
            let p = vc_png_opaque(rgba.as_ptr(), w, h, &mut n);
            assert!(!p.is_null() && n > 8);
            let bytes = slice::from_raw_parts(p, n).to_vec();
            vc_free_buf(p, n);
            let mut r = png::Decoder::new(std::io::Cursor::new(bytes)).read_info().unwrap();
            let mut buf = vec![0; r.output_buffer_size().unwrap()];
            let info = r.next_frame(&mut buf).unwrap();
            assert_eq!((info.width, info.height, info.color_type), (w, h, png::ColorType::Rgb));
            let want: Vec<u8> = rgba.chunks_exact(4).flat_map(|p| p[..3].to_vec()).collect();
            assert_eq!(&buf[..info.buffer_size()], &want[..]);
        }
    }

    #[test]
    fn datos_invalidos() {
        unsafe {
            let mut n = 0usize;
            assert!(vc_png_opaque(std::ptr::null(), 2, 2, &mut n).is_null());
            assert!(vc_png_opaque([0u8; 4].as_ptr(), 0, 1, &mut n).is_null());
            assert!(vc_png_opaque([0u8; 4].as_ptr(), 1, 1, std::ptr::null_mut()).is_null());
            vc_free_buf(std::ptr::null_mut(), 0);
        }
    }
}
