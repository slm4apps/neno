ldp x0, x1, [x27, #-16]!
mov x26, #0
cmp x0, #2
b.ne G_c_empty_d
ldr x2, [x1]
cmp x2, #0
cset x26, eq
G_c_empty_d:
