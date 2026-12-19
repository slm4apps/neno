; word s slot 0 imm12
ldr x16, [x21]
ldp x10, x11, [x21, #16]
cmp x10, #2
add x12, x11, #8
csel x0, x12, x11, eq
ldp x10, x11, [x21, #32]
cmp x10, #2
add x12, x11, #8
csel x1, x12, x11, eq
ldp x10, x11, [x21, #48]
cmp x10, #2
add x12, x11, #8
csel x2, x12, x11, eq
ldp x10, x11, [x21, #64]
cmp x10, #2
add x12, x11, #8
csel x3, x12, x11, eq
ldp x10, x11, [x21, #80]
cmp x10, #2
add x12, x11, #8
csel x4, x12, x11, eq
ldp x10, x11, [x21, #96]
cmp x10, #2
add x12, x11, #8
csel x5, x12, x11, eq
svc #0x80
b.cc G_sys_end_as_ok
sub x0, xzr, x0
G_sys_end_as_ok: mov x20, x21
mov x1, x0
mov x0, #1
add x9, x28, #3328
stp x0, x1, [x9]
