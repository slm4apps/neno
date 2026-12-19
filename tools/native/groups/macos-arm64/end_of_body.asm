mov x0, #0
mov x1, #0
stp x0, x1, [x27], #16
ldr x7, [sp, #56]
lsr x8, x7, #32
cbz x8, G_end_of_body_gk
mov w7, w7
ldr x9, [sp]
add x9, x9, x7
add x10, x28, x7
add x8, x10, x8
G_end_of_body_gl: ldp x11, x12, [x10], #16
stp x11, x12, [x9], #16
cmp x10, x8
b.lo G_end_of_body_gl
G_end_of_body_gk: ldp x0, x1, [x27, #-16]
ldr x2, [sp, #16]
cmp x0, #2
b.ne G_end_of_body_b
cmp x1, x2
b.lo G_end_of_body_b
ldr x3, [x1]
add x3, x3, #23
and x3, x3, #-16
mov x4, x2
add x5, x2, x3
cmp x1, x2
str x2, [x27, #-8]
b.eq G_end_of_body_c
G_end_of_body_a: ldr x6, [x1], #8
str x6, [x4], #8
cmp x4, x5
b.lo G_end_of_body_a
G_end_of_body_c: mov x2, x5
G_end_of_body_b: mov x4, x2
G_end_of_body_y: cmp x4, x25
b.hs G_end_of_body_x
stp xzr, xzr, [x4], #16
b G_end_of_body_y
G_end_of_body_x: mov x25, x2
ldp x28, x30, [sp]
ldr x20, [sp, #24]
ldp x21, x22, [sp, #32]
ldr x23, [sp, #48]
add sp, sp, #64
ret
