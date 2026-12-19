; word c cold -1 b26
ldp x0, x1, [x27, #-16]!
cmp x0, #1
b.ne G_v_length_a
mov x16, x20
stp x0, x1, [x20], #16
bl 16777216
sub x20, x20, #16
ldp x0, x1, [x27, #-16]!
G_v_length_a: cmp x0, #2
b.ne G_v_length_z
ldr x1, [x1]
G_v_length_z: mov x0, #1
stp x0, x1, [x27], #16
