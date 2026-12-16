//! Source reading: split a .neno file into blocks and build the context line. The shell may parse source
//! (splitting, context lines); it never chooses a byte of app code. Matches tools/grammar read_items and
//! tools/refc read_blocks: two spaces per level, `#` lines and blank lines skipped.

use std::collections::BTreeMap;

pub struct Block {
    pub lineno: usize,
    /// The block as the model sees it: the sentence, then its indented lines (two spaces per level).
    pub src: String,
}

pub struct LineItem {
    pub lineno: usize,
    pub depth: usize,
    /// The line without its indentation.
    pub text: String,
}

pub struct Source {
    pub blocks: Vec<Block>,
    /// Every source line in order (format v2: one unit per line).
    pub lines: Vec<LineItem>,
    /// `table NAME: field, field` lines, tables sorted by name, fields sorted by byte order.
    pub ctx: Vec<u8>,
}

pub fn read(text: &str) -> Result<Source, String> {
    let mut blocks: Vec<Block> = Vec::new();
    let mut lines: Vec<LineItem> = Vec::new();
    let mut prev_depth: Option<usize> = None;
    for (i, raw) in text.lines().enumerate() {
        let no = i + 1;
        let t = raw.trim();
        if t.is_empty() || t.starts_with('#') {
            continue;
        }
        // a tab counts as one level (two spaces), so a tab-indented file builds the same as a space-indented one
        let lead = &raw[..raw.len() - raw.trim_start_matches(|c| c == ' ' || c == '\t').len()];
        let indent = lead.chars().map(|c| if c == '\t' { 2 } else { 1 }).sum::<usize>();
        if indent % 2 != 0 {
            return Err(format!("line {no}: this line is indented by {indent} spaces; did you mean {} or {}? Each level is 2 spaces (or one tab)", indent - 1, indent + 1));
        }
        let depth = indent / 2;
        if depth > prev_depth.map_or(0, |d| d + 1) {
            return Err(format!("line {no}: indented too far"));
        }
        prev_depth = Some(depth);
        lines.push(LineItem { lineno: no, depth, text: t.to_string() });
        if depth == 0 {
            blocks.push(Block { lineno: no, src: t.to_string() });
        } else {
            let b = blocks.last_mut().ok_or(format!("line {no}: indented too far"))?;
            b.src.push('\n');
            b.src.push_str(&"  ".repeat(depth));
            b.src.push_str(t);
        }
    }
    let mut tables: BTreeMap<String, Vec<String>> = BTreeMap::new();
    for b in &blocks {
        if let Some((name, fields)) = table_decl(&b.src) {
            tables.insert(name, fields);
        }
    }
    let ctx = tables
        .iter()
        .map(|(t, f)| {
            let mut f = f.clone();
            f.sort();
            format!("table {t}: {}", f.join(", "))
        })
        .collect::<Vec<_>>()
        .join("\n");
    Ok(Source { blocks, lines, ctx: ctx.into_bytes() })
}

/// `there is a table NAME with a, b and c` -> (NAME, [a, b, c])
fn table_decl(sentence: &str) -> Option<(String, Vec<String>)> {
    let spaced = sentence.replace(',', " , ");
    let w: Vec<&str> = spaced.split_whitespace().collect();
    if w.len() < 7 || w[..4] != ["there", "is", "a", "table"] || w[5] != "with" {
        return None;
    }
    let fields: Vec<String> = w[6..].iter().filter(|x| **x != "," && **x != "and").map(|x| x.to_string()).collect();
    Some((w[4].to_string(), fields))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn splits_blocks_and_skips_comments() {
        let s = read("# note\nserve on port 8080\n\nwhen someone GETs /\n  # inner\n  reply with \"Hi\"\n").unwrap();
        assert_eq!(s.blocks.len(), 2);
        assert_eq!(s.blocks[0].src, "serve on port 8080");
        assert_eq!(s.blocks[0].lineno, 2);
        assert_eq!(s.blocks[1].src, "when someone GETs /\n  reply with \"Hi\"");
        assert!(s.ctx.is_empty());
    }

    #[test]
    fn hash_inside_a_string_is_text() {
        let s = read("when someone GETs /\n  reply with \"a # b\"\n").unwrap();
        assert!(s.blocks[0].src.contains("a # b"));
    }

    #[test]
    fn builds_the_context_line_sorted() {
        let s = read("there is a table users with name and email\nthere is a table posts with title, body and author\n").unwrap();
        assert_eq!(String::from_utf8(s.ctx).unwrap(), "table posts: author, body, title\ntable users: email, name");
    }

    #[test]
    fn rejects_odd_indent_and_over_indent() {
        assert!(read("serve on port 1\n   reply\n").is_err());
        assert!(read("serve on port 1\n    reply\n").is_err());
        assert!(read("  reply\n").is_err());
    }
}
