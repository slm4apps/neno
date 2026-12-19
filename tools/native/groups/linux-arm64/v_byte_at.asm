; word s slot 0 imm12
; word c cold -1 b26
ldp x0, x1, [x27, #-16]!
add x9, x28, #3328
ldp x2, x3, [x9]
cmp x2, #2
ccmp x0, #1, #0, eq
b.ne G_v_byte_at_k
ldr x4, [x3]
cmp x1, x4
b.hs G_v_byte_at_k
add x3, x3, #8
ldrb w1, [x3, x1]
mov x0, #1
stp x0, x1, [x27], #16
b G_v_byte_at_e
G_v_byte_at_k: mov x16, x20
stp x2, x3, [x20], #16
stp x0, x1, [x20], #16
add x4, x0, x2, lsl #2
mov x5, #1
stp x5, x4, [x20], #16
bl 16777220
sub x20, x20, #48
G_v_byte_at_e:
