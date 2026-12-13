//! Cifrado de Vynote en nativo: XChaCha20-Poly1305 y Argon2id, con el mismo resultado exacto que
//! `package:cryptography` (ver lib/sync/e2e_crypto.dart). API C para usar por FFI.
//! También el PNG de las hojas exportadas (módulo [png_hoja]): es la librería nativa que va en todas las plataformas.

mod png_hoja;

use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::aead::AeadInPlace;
use chacha20poly1305::{Key, KeyInit, Tag, XChaCha20Poly1305, XNonce};
use std::slice;
use zeroize::Zeroize;

const TAG_LEN: usize = 16;

/// Un puntero nulo solo vale con largo 0.
unsafe fn input<'a>(p: *const u8, len: usize) -> Option<&'a [u8]> {
    if len == 0 {
        Some(&[])
    } else if p.is_null() {
        None
    } else {
        Some(slice::from_raw_parts(p, len))
    }
}

/// Cifra `plain` y escribe en `out` el texto cifrado seguido de la etiqueta (plain_len + 16 bytes).
/// 0 = ok, <0 = argumentos inválidos.
#[no_mangle]
pub unsafe extern "C" fn vc_xchacha_seal(
    key: *const u8,
    nonce: *const u8,
    aad: *const u8,
    aad_len: usize,
    plain: *const u8,
    plain_len: usize,
    out: *mut u8,
) -> i32 {
    if key.is_null() || nonce.is_null() || out.is_null() || plain_len > isize::MAX as usize - TAG_LEN {
        return -1;
    }
    let (Some(aad), Some(plain)) = (input(aad, aad_len), input(plain, plain_len)) else {
        return -1;
    };
    let cipher = XChaCha20Poly1305::new(Key::from_slice(slice::from_raw_parts(key, 32)));
    let nonce = XNonce::from_slice(slice::from_raw_parts(nonce, 24));
    let out = slice::from_raw_parts_mut(out, plain_len + TAG_LEN);
    let (body, tag_out) = out.split_at_mut(plain_len);
    body.copy_from_slice(plain);
    match cipher.encrypt_in_place_detached(nonce, aad, body) {
        Ok(tag) => {
            tag_out.copy_from_slice(&tag);
            0
        }
        Err(_) => -2,
    }
}

/// Descifra `data` (cifrado || etiqueta) y escribe `data_len - 16` bytes en `out`.
/// 0 = ok, 1 = falló la autenticación, <0 = argumentos inválidos.
#[no_mangle]
pub unsafe extern "C" fn vc_xchacha_open(
    key: *const u8,
    nonce: *const u8,
    aad: *const u8,
    aad_len: usize,
    data: *const u8,
    data_len: usize,
    out: *mut u8,
) -> i32 {
    if key.is_null() || nonce.is_null() || data.is_null() || data_len < TAG_LEN {
        return -1;
    }
    let body_len = data_len - TAG_LEN;
    if body_len > 0 && out.is_null() {
        return -1;
    }
    let Some(aad) = input(aad, aad_len) else {
        return -1;
    };
    let data = slice::from_raw_parts(data, data_len);
    let cipher = XChaCha20Poly1305::new(Key::from_slice(slice::from_raw_parts(key, 32)));
    let nonce = XNonce::from_slice(slice::from_raw_parts(nonce, 24));
    let (body, tag) = data.split_at(body_len);
    let out = if body_len == 0 { &mut [][..] } else { slice::from_raw_parts_mut(out, body_len) };
    out.copy_from_slice(body);
    match cipher.decrypt_in_place_detached(nonce, aad, out, Tag::from_slice(tag)) {
        Ok(()) => 0,
        Err(_) => {
            // No dejar texto sin autenticar en la salida.
            out.zeroize();
            1
        }
    }
}

/// Argon2id (versión 0x13, sin secreto ni datos asociados). 0 = ok, <0 = parámetros inválidos.
#[no_mangle]
pub unsafe extern "C" fn vc_argon2id(
    pass: *const u8,
    pass_len: usize,
    salt: *const u8,
    salt_len: usize,
    m_kib: u32,
    t: u32,
    p: u32,
    out: *mut u8,
    out_len: usize,
) -> i32 {
    if out.is_null() || out_len == 0 {
        return -1;
    }
    let (Some(pass), Some(salt)) = (input(pass, pass_len), input(salt, salt_len)) else {
        return -1;
    };
    let Ok(params) = Params::new(m_kib, t, p, Some(out_len)) else {
        return -2;
    };
    let argon = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    let out = slice::from_raw_parts_mut(out, out_len);
    match argon.hash_password_into(pass, salt, out) {
        Ok(()) => 0,
        Err(_) => -3,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seal(key: &[u8; 32], nonce: &[u8; 24], aad: &[u8], plain: &[u8]) -> Vec<u8> {
        let mut out = vec![0u8; plain.len() + 16];
        let r = unsafe {
            vc_xchacha_seal(key.as_ptr(), nonce.as_ptr(), aad.as_ptr(), aad.len(), plain.as_ptr(), plain.len(), out.as_mut_ptr())
        };
        assert_eq!(r, 0);
        out
    }

    fn open(key: &[u8; 32], nonce: &[u8; 24], aad: &[u8], data: &[u8]) -> (i32, Vec<u8>) {
        let mut out = vec![0u8; data.len().saturating_sub(16)];
        let r = unsafe {
            vc_xchacha_open(key.as_ptr(), nonce.as_ptr(), aad.as_ptr(), aad.len(), data.as_ptr(), data.len(), out.as_mut_ptr())
        };
        (r, out)
    }

    #[test]
    fn ida_y_vuelta() {
        let key = [7u8; 32];
        let nonce = [9u8; 24];
        for n in [0usize, 1, 15, 16, 17, 1000] {
            let plain: Vec<u8> = (0..n).map(|i| i as u8).collect();
            let c = seal(&key, &nonce, b"aad", &plain);
            assert_eq!(c.len(), n + 16);
            let (r, back) = open(&key, &nonce, b"aad", &c);
            assert_eq!(r, 0);
            assert_eq!(back, plain);
        }
    }

    #[test]
    fn un_byte_cambiado_falla() {
        let key = [1u8; 32];
        let nonce = [2u8; 24];
        let c = seal(&key, &nonce, b"ruta", b"hola mundo");
        for i in 0..c.len() {
            let mut m = c.clone();
            m[i] ^= 1;
            assert_eq!(open(&key, &nonce, b"ruta", &m).0, 1, "byte {i}");
        }
        assert_eq!(open(&key, &nonce, b"otra", &c).0, 1);
        assert_eq!(open(&key, &nonce, b"ruta", &c[..5]).0, -1);
    }

    #[test]
    fn argon2id_determinista() {
        // Determinista, cambia con la sal y rechaza parámetros inválidos. La igualdad con Dart se prueba en test/sync.
        let mut a = [0u8; 32];
        let mut b = [0u8; 32];
        let mut c = [0u8; 32];
        unsafe {
            assert_eq!(vc_argon2id(b"frase".as_ptr(), 5, [1u8; 16].as_ptr(), 16, 8, 1, 1, a.as_mut_ptr(), 32), 0);
            assert_eq!(vc_argon2id(b"frase".as_ptr(), 5, [1u8; 16].as_ptr(), 16, 8, 1, 1, b.as_mut_ptr(), 32), 0);
            assert_eq!(vc_argon2id(b"frase".as_ptr(), 5, [2u8; 16].as_ptr(), 16, 8, 1, 1, c.as_mut_ptr(), 32), 0);
            assert_eq!(vc_argon2id(b"frase".as_ptr(), 5, [2u8; 16].as_ptr(), 16, 0, 1, 1, c.as_mut_ptr(), 32), -2);
        }
        assert_eq!(a, b);
        assert_ne!(a, c);
    }
}
