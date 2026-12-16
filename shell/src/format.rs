//! The pair format: what goes into the model
//! (context line + source block) and how its output tokens are read back into a unit.

use crate::abi::Unit;

pub const CTX: usize = 256;
pub const SRC: usize = 257;
pub const BIN: usize = 258;
pub const FIX: usize = 259;
pub const ASK: usize = 260;
pub const STR: usize = 261;
pub const SUB: usize = 262;
pub const ENDSUB: usize = 263;
pub const END: usize = 264;

pub enum Output {
    Bin(Unit),
    Fix(Vec<u8>, Unit),
    Ask(Vec<u8>),
}

/// Model input: <CTX> context bytes <SRC> source bytes.
pub fn input_tokens(ctx: &[u8], src: &[u8]) -> Vec<usize> {
    let mut t = vec![CTX];
    t.extend(ctx.iter().map(|&b| b as usize));
    t.push(SRC);
    t.extend(src.iter().map(|&b| b as usize));
    t
}

struct Cur<'a> {
    t: &'a [usize],
    i: usize,
}

impl Cur<'_> {
    fn peek(&self) -> Option<usize> {
        self.t.get(self.i).copied()
    }
    fn take(&mut self) -> Result<usize, String> {
        let v = self.peek().ok_or("output ends too early")?;
        self.i += 1;
        Ok(v)
    }
    fn expect(&mut self, m: usize, name: &str) -> Result<(), String> {
        let v = self.take()?;
        if v != m {
            return Err(format!("expected <{name}>, found token {v}"));
        }
        Ok(())
    }
    fn bytes_until(&mut self, stops: &[usize]) -> Result<Vec<u8>, String> {
        let mut out = Vec::new();
        while let Some(v) = self.peek() {
            if stops.contains(&v) {
                break;
            }
            self.i += 1;
            if v > 255 {
                return Err(format!("unexpected marker token {v} inside bytes"));
            }
            out.push(v as u8);
        }
        Ok(out)
    }
}

fn unit(c: &mut Cur) -> Result<Unit, String> {
    let code = c.bytes_until(&[STR])?;
    c.expect(STR, "STR")?;
    let blob = c.bytes_until(&[SUB, ENDSUB, END])?;
    if !blob.is_empty() && blob.last() != Some(&0) {
        return Err("string list does not end with a zero byte".into());
    }
    let strings = if blob.is_empty() { vec![] } else { blob[..blob.len() - 1].split(|&b| b == 0).map(|s| s.to_vec()).collect() };
    let mut children = Vec::new();
    while c.peek() == Some(SUB) {
        c.take()?;
        children.push(unit(c)?);
        c.expect(ENDSUB, "ENDSUB")?;
    }
    Ok(Unit { code, strings, children })
}

/// Reads the model's output tokens (which start at <BIN>, <FIX> or <ASK> and end at <END>).
pub fn parse_output(toks: &[usize]) -> Result<Output, String> {
    let mut c = Cur { t: toks, i: 0 };
    let kind = c.take()?;
    let out = match kind {
        BIN => Output::Bin(unit(&mut c)?),
        FIX => {
            let line = c.bytes_until(&[BIN])?;
            c.expect(BIN, "BIN")?;
            Output::Fix(line, unit(&mut c)?)
        }
        ASK => Output::Ask(c.bytes_until(&[END])?),
        _ => return Err("output must start with <BIN>, <FIX> or <ASK>".into()),
    };
    c.expect(END, "END")?;
    if c.peek().is_some() {
        return Err("tokens after <END>".into());
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn input_has_ctx_and_src_markers() {
        let t = input_tokens(b"ab", b"x");
        assert_eq!(t, vec![CTX, 97, 98, SRC, 120]);
    }

    #[test]
    fn parses_a_unit_with_strings_and_a_child() {
        // BIN [code 1,2] STR "a\0b\0" SUB [code 3] STR (none) ENDSUB END
        let t = vec![BIN, 1, 2, STR, 97, 0, 98, 0, SUB, 3, STR, ENDSUB, END];
        match parse_output(&t).unwrap() {
            Output::Bin(u) => {
                assert_eq!(u.code, vec![1, 2]);
                assert_eq!(u.strings, vec![b"a".to_vec(), b"b".to_vec()]);
                assert_eq!(u.children.len(), 1);
                assert_eq!(u.children[0].code, vec![3]);
                assert!(u.children[0].strings.is_empty());
            }
            _ => panic!("expected BIN"),
        }
    }

    #[test]
    fn rejects_missing_end_and_trailing_tokens() {
        assert!(parse_output(&[BIN, 1, STR]).is_err());
        assert!(parse_output(&[BIN, 1, STR, END, 5]).is_err());
        assert!(parse_output(&[7]).is_err());
    }
}
