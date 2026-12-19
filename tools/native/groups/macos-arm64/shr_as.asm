; word s slot 0 imm12
; word c cold -1 b26
ldp x0, x1, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
cmp x0, #1
ccmp x2, #1, #0, eq
b.ne G_shr_as_k
cmp x1, #63
b.hi G_shr_as_k
lsr x5, x3, x1
b G_shr_as_st
G_shr_as_k: mov x16, x20
stp x2, x3, [x20], #16
stp x0, x1, [x20], #16
add x4, x0, x2, lsl #2
mov x5, #1
stp x5, x4, [x20], #16
bl 16777220
sub x20, x20, #48
ldp x0, x5, [x27, #-16]!
G_shr_as_st: add x9, x28, #3328
stp x0, x5, [x9]
