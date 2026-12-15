//! Corrector ortográfico nativo para Vynote en la PC (Linux y Windows): los diccionarios de Hunspell cargados con
//! `spellbook`, que ocupa una fracción de la memoria de la versión en Dart. API en C para `dart:ffi`; los textos van
//! en UTF-8 (puntero + largo). Ninguna función deja escapar un pánico: lo convierte en un código de error.

// Las funciones son `unsafe extern "C"`: el que llama (los bindings de Dart) pasa punteros válidos con su largo.
#![allow(clippy::missing_safety_doc)]

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::slice;

use spellbook::Dictionary;

unsafe fn text<'a>(p: *const u8, len: usize) -> Option<&'a str> {
    if p.is_null() && len > 0 {
        return None;
    }
    let b = if len == 0 { &[][..] } else { slice::from_raw_parts(p, len) };
    std::str::from_utf8(b).ok()
}

/// Carga un diccionario (.aff y .dic). Devuelve el diccionario o null si los textos no son UTF-8 o no se pueden leer.
/// Se libera con [vs_free].
#[no_mangle]
pub unsafe extern "C" fn vs_open(aff: *const u8, aff_len: usize, dic: *const u8, dic_len: usize) -> *mut Dictionary {
    catch_unwind(AssertUnwindSafe(|| {
        let (Some(aff), Some(dic)) = (text(aff, aff_len), text(dic, dic_len)) else {
            return std::ptr::null_mut();
        };
        match Dictionary::new(aff, dic) {
            Ok(d) => Box::into_raw(Box::new(d)),
            Err(_) => std::ptr::null_mut(),
        }
    }))
    .unwrap_or(std::ptr::null_mut())
}

/// Libera un diccionario de [vs_open] (null no hace nada).
#[no_mangle]
pub unsafe extern "C" fn vs_free(d: *mut Dictionary) {
    if !d.is_null() {
        drop(Box::from_raw(d));
    }
}

/// 1 si la palabra está bien, 0 si está mal, -1 si los datos no sirven (o hubo un pánico).
#[no_mangle]
pub unsafe extern "C" fn vs_check(d: *const Dictionary, w: *const u8, len: usize) -> i32 {
    if d.is_null() {
        return -1;
    }
    catch_unwind(AssertUnwindSafe(|| match text(w, len) {
        Some(w) => (*d).check(w) as i32,
        None => -1,
    }))
    .unwrap_or(-1)
}

/// Hasta `max` sugerencias para la palabra, la mejor primero, separadas por '\n' en `out` (de `cap` bytes).
/// Devuelve los bytes que ocupan (si es más que `cap` no se escribe nada: hay que volver a pedir con más lugar),
/// o -1 si los datos no sirven (o hubo un pánico).
#[no_mangle]
pub unsafe extern "C" fn vs_suggest(
    d: *const Dictionary,
    w: *const u8,
    len: usize,
    max: usize,
    out: *mut u8,
    cap: usize,
) -> isize {
    if d.is_null() {
        return -1;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let Some(w) = text(w, len) else { return -1 };
        let mut s = Vec::new();
        (*d).suggest(w, &mut s);
        s.truncate(max);
        let joined = s.join("\n");
        let n = joined.len();
        if n <= cap && !out.is_null() {
            std::ptr::copy_nonoverlapping(joined.as_ptr(), out, n);
        }
        n as isize
    }))
    .unwrap_or(-1)
}

#[cfg(test)]
mod tests {
    use super::*;

    const AFF: &str = "SET UTF-8\nSFX S Y 1\nSFX S 0 s .\n";
    const DIC: &str = "2\ncasa/S\nperro\n";

    #[test]
    fn abre_chequea_y_sugiere() {
        unsafe {
            let d = vs_open(AFF.as_ptr(), AFF.len(), DIC.as_ptr(), DIC.len());
            assert!(!d.is_null());
            for (w, ok) in [("casa", 1), ("casas", 1), ("perro", 1), ("perros", 0), ("caza", 0)] {
                assert_eq!(vs_check(d, w.as_ptr(), w.len()), ok, "{w}");
            }
            let mut buf = [0u8; 64];
            let n = vs_suggest(d, "cassa".as_ptr(), 5, 3, buf.as_mut_ptr(), buf.len());
            assert!(n > 0);
            let sug: Vec<&str> = std::str::from_utf8(&buf[..n as usize]).unwrap().split('\n').collect();
            assert!(sug.contains(&"casa") && sug.len() <= 3, "{sug:?}");
            // sin lugar: dice cuánto hace falta y no escribe
            assert_eq!(vs_suggest(d, "cassa".as_ptr(), 5, 3, buf.as_mut_ptr(), 0), n);
            vs_free(d);
        }
    }

    #[test]
    fn datos_invalidos() {
        unsafe {
            let bad = [0xffu8, 0xfe];
            assert!(vs_open(bad.as_ptr(), 2, DIC.as_ptr(), DIC.len()).is_null());
            assert_eq!(vs_check(std::ptr::null(), bad.as_ptr(), 2), -1);
            let d = vs_open(AFF.as_ptr(), AFF.len(), DIC.as_ptr(), DIC.len());
            assert_eq!(vs_check(d, bad.as_ptr(), 2), -1);
            assert_eq!(vs_check(d, std::ptr::null(), 0), 1); // palabra vacía: no se marca
            vs_free(d);
            vs_free(std::ptr::null_mut());
        }
    }
}
