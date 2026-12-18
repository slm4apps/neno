//! The unit format and the chunk table.
//! A unit's code is PROLOGUE + 12-byte chunks + EPILOGUE; every chunk is a fixed template that calls one
//! runtime function by table index. No operand is computed here: chunk k is the template for op k.

use crate::abi_table::{Op, OPS};

pub const PROLOGUE: [u32; 5] = [0xA9BE7BFD, 0xA90153F3, 0x910003FD, 0xAA0003F4, 0xAA0103F3];
pub const EPILOGUE: [u32; 3] = [0xA94153F3, 0xA8C27BFD, 0xD65F03C0];
pub const CHUNK_LEN: usize = 12;

#[derive(Clone, Debug, PartialEq)]
pub struct Unit {
    pub code: Vec<u8>,
    pub strings: Vec<Vec<u8>>,
    pub children: Vec<Unit>,
}

fn words(w: &[u32]) -> Vec<u8> {
    w.iter().flat_map(|x| x.to_le_bytes()).collect()
}

pub fn prologue() -> Vec<u8> {
    words(&PROLOGUE)
}

pub fn epilogue() -> Vec<u8> {
    words(&EPILOGUE)
}

/// The 12-byte template for op index k: ldr x16,[x19,#8*k]; mov x0,x20; blr x16.
pub fn chunk(k: usize) -> Vec<u8> {
    words(&[0xF9400270 | ((k as u32) << 10), 0xAA1403E0, 0xD63F0200])
}

pub fn op(i: usize) -> &'static Op {
    &OPS[i]
}

/// Bytes -> op indexes, or a message naming what is wrong (the validator's core).
pub fn decode_code(code: &[u8]) -> Result<Vec<usize>, String> {
    let (pro, epi) = (prologue(), epilogue());
    if !code.starts_with(&pro) {
        return Err("unit does not start with the prologue".into());
    }
    if !code.ends_with(&epi) || code.len() < pro.len() + epi.len() {
        return Err("unit does not end with the epilogue".into());
    }
    let body = &code[pro.len()..code.len() - epi.len()];
    if body.len() % CHUNK_LEN != 0 {
        return Err("code between prologue and epilogue is not a whole number of chunks".into());
    }
    let mut ops = Vec::new();
    for (i, c) in body.chunks(CHUNK_LEN).enumerate() {
        match (0..OPS.len()).find(|&k| chunk(k) == c) {
            Some(k) => ops.push(k),
            None => return Err(format!("chunk {i} is not a known chunk: {}", hex(c))),
        }
    }
    Ok(ops)
}

pub fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chunk_matches_the_python_template() {
        // op 0 (d_port) is `ldr x16,[x19]; mov x0,x20; blr x16`
        assert_eq!(hex(&chunk(0)), "700240f9e00314aa00023fd6");
    }

    #[test]
    fn decode_round_trip() {
        let mut code = prologue();
        code.extend(chunk(0));
        code.extend(epilogue());
        assert_eq!(decode_code(&code).unwrap(), vec![0]);
    }

    #[test]
    fn decode_rejects_unknown_chunk() {
        let mut code = prologue();
        code.extend([0u8; 12]);
        code.extend(epilogue());
        assert!(decode_code(&code).unwrap_err().contains("not a known chunk"));
    }

    #[test]
    fn table_is_the_python_one() {
        assert_eq!(OPS.len(), 119);
        assert_eq!(OPS[0].name, "d_port");
    }
}
