; word c cold -1 b26
ldp x0, x1, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
cmp x0, #1
ccmp x2, #1, #0, eq
b.ne G_c_at_least_k
cmp x3, x1
cset x26, ge
b G_c_at_least_d
G_c_at_least_k: mov x16, x20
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
G_c_at_least_d:
