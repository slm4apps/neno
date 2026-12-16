//! Shell-side check that compares and never chooses a byte: every string in the model's unit must occur in
//! the source block (or its context lines), as written or with escapes resolved. A miscopied string, the
//! silent kind of miscompile ("Hello, world" built as "chelo, logu"), fails the build instead of shipping.

use crate::abi::Unit;

pub fn unescape(b: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'\\' && i + 1 < b.len() {
            match b[i + 1] {
                b'n' => out.push(b'\n'),
                b't' => out.push(b'\t'),
                b'"' => out.push(b'"'),
                b'\\' => out.push(b'\\'),
                c => {
                    out.push(b'\\');
                    out.push(c);
                }
            }
            i += 2;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    out
}

fn contains(hay: &[u8], needle: &[u8]) -> bool {
    needle.is_empty() || hay.windows(needle.len()).any(|w| w == needle)
}

fn collect<'a>(u: &'a Unit, out: &mut Vec<&'a Vec<u8>>) {
    out.extend(u.strings.iter());
    for c in &u.children {
        collect(c, out);
    }
}

/// The strings of `unit` that do not occur in the source block or its context.
pub fn missing_strings(unit: &Unit, ctx: &[u8], src: &[u8]) -> Vec<String> {
    let mut hay = ctx.to_vec();
    hay.push(b'\n');
    hay.extend_from_slice(src);
    let un = unescape(&hay);
    let mut all = Vec::new();
    collect(unit, &mut all);
    all.into_iter()
        .filter(|s| !contains(&hay, s) && !contains(&un, s))
        .map(|s| String::from_utf8_lossy(s).into_owned())
        .collect()
}

fn is_space(b: u8) -> bool {
    matches!(b, b' ' | b'\t' | b'\r' | b'\n')
}

/// `s` is a whole token of `text`, not a piece of one. A prefix of a number or path ("2812" for "28123",
/// "/34" for "/342") passes a plain substring check and would be a silent miscompile. Same rule as
/// `whole_token` in the Neno training tools (not published).
fn whole_token(text: &[u8], s: &[u8]) -> bool {
    if s.is_empty() {
        return true;
    }
    if text.len() < s.len() {
        return false;
    }
    (0..=text.len() - s.len()).any(|i| {
        if &text[i..i + s.len()] != s {
            return false;
        }
        let j = i + s.len();
        let left = i == 0 || is_space(text[i - 1]) || matches!(text[i - 1], b'(' | b',' | b'"' | b'\'');
        let right = j == text.len()
            || is_space(text[j])
            || matches!(text[j], b')' | b'"' | b'\'')
            || (matches!(text[j], b'.' | b',' | b';' | b':' | b'!' | b'?') && (j + 1 == text.len() || is_space(text[j + 1])));
        left && right
    })
}

/// Format v2 check: a string the shell placed itself (`placed`, the quoted text of the line) is right by
/// construction; every other string is a word the model copied, and must be a whole token of the line or of
/// the context. Returns the strings that are not.
pub fn missing_tokens(unit: &Unit, ctx: &[u8], line: &[u8], placed: &[Vec<u8>]) -> Vec<String> {
    let mut hay = ctx.to_vec();
    hay.push(b'\n');
    hay.extend_from_slice(line);
    let mut all = Vec::new();
    collect(unit, &mut all);
    all.into_iter()
        .filter(|s| !placed.iter().any(|p| p == *s) && !whole_token(&hay, s))
        .map(|s| String::from_utf8_lossy(s).into_owned())
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn unit(strings: &[&str], kids: Vec<Unit>) -> Unit {
        Unit { code: vec![], strings: strings.iter().map(|s| s.as_bytes().to_vec()).collect(), children: kids }
    }

    #[test]
    fn finds_a_miscopied_string() {
        let u = unit(&["GETs", "/"], vec![unit(&["chelo, logu"], vec![])]);
        let src = b"when someone GETs /\n  reply with \"Hello, world\"";
        assert_eq!(missing_strings(&u, b"", src), vec!["chelo, logu".to_string()]);
    }

    #[test]
    fn accepts_exact_copies_and_resolved_escapes() {
        let u = unit(&["GETs", "/"], vec![unit(&["Hello, world", "a\nb"], vec![])]);
        let src = b"when someone GETs /\n  reply with \"Hello, world\" and \"a\\nb\"";
        assert!(missing_strings(&u, b"", src).is_empty());
    }

    #[test]
    fn context_names_count_as_source() {
        let u = unit(&["email"], vec![]);
        assert!(missing_strings(&u, b"table users: email, name", b"x").is_empty());
    }

    #[test]
    fn a_truncated_number_or_path_is_not_a_whole_token() {
        let line = b"serve on port 28123";
        assert!(missing_tokens(&unit(&["28123"], vec![]), b"", line, &[]).is_empty());
        assert_eq!(missing_tokens(&unit(&["2812"], vec![]), b"", line, &[]), vec!["2812".to_string()]);
        let route = b"when someone PUTs /342";
        assert!(missing_tokens(&unit(&["PUTs", "/342"], vec![]), b"", route, &[]).is_empty());
        assert!(!missing_tokens(&unit(&["PUTs", "/34"], vec![]), b"", route, &[]).is_empty());
        assert!(!missing_tokens(&unit(&["PUTs", "342"], vec![]), b"", route, &[]).is_empty());
    }

    #[test]
    fn punctuation_after_a_token_is_fine_but_a_decimal_point_is_not_a_boundary() {
        assert!(missing_tokens(&unit(&["5"], vec![]), b"", b"set x to 5.", &[]).is_empty());
        assert!(!missing_tokens(&unit(&["5"], vec![]), b"", b"set x to 5.5", &[]).is_empty());
        assert!(missing_tokens(&unit(&["email"], vec![]), b"table users: email, name", b"x", &[]).is_empty());
    }

    #[test]
    fn text_placed_by_the_shell_is_not_checked_again() {
        let placed = vec![b"Hello, world".to_vec()];
        assert!(missing_tokens(&unit(&["Hello, world"], vec![]), b"", b"reply with \"Hello, world\"", &placed).is_empty());
        assert!(!missing_tokens(&unit(&["chelo, logu"], vec![]), b"", b"reply with \"Hello, world\"", &placed).is_empty());
    }
}
