; word c cold -1 b26
hint #6
ldp x0, x1, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
mov x26, #0
cmp x0, #1
ccmp x2, #1, #0, eq
b.ne G_c_not_equal_t
cmp x1, x3
cset x26, eq
b G_c_not_equal_d
G_c_not_equal_t: cmp x0, #2
ccmp x2, #2, #0, eq
b.ne G_c_not_equal_k
ldr x4, [x1], #8
ldr x5, [x3], #8
cmp x4, x5
b.ne G_c_not_equal_d
cbz x4, G_c_not_equal_h
G_c_not_equal_l: ldr x6, [x1], #8
ldr x7, [x3], #8
cmp x6, x7
b.ne G_c_not_equal_d
subs x4, x4, #8
b.hi G_c_not_equal_l
G_c_not_equal_h: mov x26, #1
b G_c_not_equal_d
G_c_not_equal_k: mov x16, x20
stp x2, x3, [x20], #16
stp x0, x1, [x20], #16
add x4, x0, x2, lsl #2
mov x5, #1
stp x5, x4, [x20], #16
bl 16777216
sub x20, x20, #48
ldp x0, x1, [x27, #-16]!
cmp x1, #0
cset x26, ne
G_c_not_equal_d:
eor x26, x26, #1
