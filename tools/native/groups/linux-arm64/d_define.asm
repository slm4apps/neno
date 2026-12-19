; word z size -1 imm16
; word gb gbase -1 imm16
; word gn gcount -1 imm16
stp x28, x30, [sp, #-64]!
stp x25, x20, [sp, #16]
stp x21, x22, [sp, #32]
str x23, [sp, #48]
mov x28, x16
mov w12, #53248
add x12, x28, x12
G_d_define_l: cmp x20, x12
b.hs G_d_define_d
stp xzr, xzr, [x20], #16
b G_d_define_l
G_d_define_d: mov x20, x12
mov x22, #1
mov x23, #0
mov w3, #53249
mov w4, #53250
orr x5, x3, x4, lsl #32
str x5, [sp, #56]
ldr x2, [sp]
add x2, x2, x3
add x5, x28, x3
add x4, x2, x4
G_d_define_m: cmp x2, x4
b.hs G_d_define_e
ldp x6, x7, [x2], #16
stp x6, x7, [x5], #16
b G_d_define_m
G_d_define_e:
