//! Writes the units as aarch64 GNU assembler text (ported from abi.emit_asm): one `struct unit` per unit
//! {code, strings, children}, and the `neno_units` table the runtime walks at boot. Only places bytes the
//! model emitted; it never creates or changes code.

use crate::abi::Unit;
use crate::abi_table::ABI_VERSION;

#[derive(Default)]
struct Out {
    n: usize,
    text: Vec<String>,
    ro: Vec<String>,
    data: Vec<String>,
}

fn bytes(b: &[u8]) -> String {
    b.iter().map(|x| x.to_string()).collect::<Vec<_>>().join(",")
}

fn lay(u: &Unit, o: &mut Out) -> usize {
    let i = o.n;
    o.n += 1;
    let kids: Vec<usize> = u.children.iter().map(|c| lay(c, o)).collect();
    o.text.push(format!("    .balign 4\nunit{i}_code:\n    .byte {}", bytes(&u.code)));
    let mut ro = format!("unit{i}_str:\n");
    for s in &u.strings {
        let mut z = s.clone();
        z.push(0);
        ro.push_str(&format!("    .byte {}\n", bytes(&z)));
    }
    ro.push_str("    .byte 0");
    o.ro.push(ro);
    let mut k = format!("    .balign 8\nunit{i}_kids:\n");
    for c in kids {
        k.push_str(&format!("    .quad unit{c}\n"));
    }
    k.push_str("    .quad 0");
    o.data.push(k);
    o.data.push(format!("    .balign 8\nunit{i}:\n    .quad unit{i}_code\n    .quad unit{i}_str\n    .quad unit{i}_kids"));
    i
}

pub fn emit(top: &[Unit], macho: bool) -> String {
    let mut o = Out::default();
    let tops: Vec<usize> = top.iter().map(|u| lay(u, &mut o)).collect();
    let u = if macho { "_" } else { "" };
    let ro = if macho { "    .section __TEXT,__const" } else { "    .section .rodata" };
    let mut out: Vec<String> = vec!["    .text".into()];
    out.extend(o.text);
    out.push(ro.into());
    out.extend(o.ro);
    out.push("    .data".into());
    out.extend(o.data);
    out.push("    .balign 8".into());
    out.push(format!("    .globl {u}neno_units"));
    out.push(format!("{u}neno_units:"));
    out.extend(tops.iter().map(|t| format!("    .quad unit{t}")));
    out.push(format!("    .globl {u}neno_unit_count\n{u}neno_unit_count:\n    .quad {}", tops.len()));
    out.push(format!("    .globl {u}neno_abi_version\n{u}neno_abi_version:\n    .quad {ABI_VERSION}"));
    out.push(String::new());
    out.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lays_out_a_unit_with_one_child() {
        let child = Unit { code: vec![9], strings: vec![b"hi".to_vec()], children: vec![] };
        let top = Unit { code: vec![1, 2], strings: vec![b"GETs".to_vec(), b"/".to_vec()], children: vec![child] };
        let s = emit(&[top], true);
        assert!(s.contains("unit0_code:\n    .byte 1,2"));
        assert!(s.contains("unit1_code:\n    .byte 9"));
        assert!(s.contains("    .byte 104,105,0\n    .byte 0"));
        assert!(s.contains("unit0_kids:\n    .quad unit1\n    .quad 0"));
        assert!(s.contains("_neno_unit_count:\n    .quad 1"));
    }
}
