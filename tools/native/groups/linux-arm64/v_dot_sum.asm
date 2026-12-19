; word a slot 0 imm12
; word b slot 1 imm12
b G_v_dot_sum_S
G_v_dot_sum_trap: brk #70
G_v_dot_sum_S:
ldp x0, x1, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
ldp x4, x5, [x27, #-16]!
add x9, x28, #3328
ldp x6, x7, [x9]
add x10, x28, #3329
ldp x8, x9, [x10]
cmp x0, #1
ccmp x2, #1, #0, eq
ccmp x4, #1, #0, eq
ccmp x6, #2, #0, eq
ccmp x8, #2, #0, eq
b.ne G_v_dot_sum_trap
ldr x10, [x7]
subs x10, x10, x3
b.lo G_v_dot_sum_trap
cmp x5, x10, lsr #1
b.hi G_v_dot_sum_trap
ldr x11, [x9]
subs x11, x11, x1
b.lo G_v_dot_sum_trap
cmp x5, x11, lsr #2
b.hi G_v_dot_sum_trap
add x7, x7, x3
add x9, x9, x1
mov x1, #0
cbz x5, G_v_dot_sum_d
add x7, x7, #8
add x9, x9, #4
G_v_dot_sum_l: ldrb w4, [x7], #1
ldrb w2, [x7], #1
orr x4, x4, x2, lsl #8
lsl x4, x4, #48
add x4, xzr, x4, asr #48
ldr x6, [x9], #4
add x6, xzr, x6, asr #32
mul x4, x4, x6
add x1, x1, x4
subs x5, x5, #1
b.ne G_v_dot_sum_l
G_v_dot_sum_d: mov x0, #1
stp x0, x1, [x27], #16
