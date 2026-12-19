; word s0 slotq 0 q12
; word p phr -1 b26
movz w17, #74
mov x16, x20
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20, #16]
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20, #0]
add x20, x20, #32
bl 16777220
sub x20, x20, #32
ldr q0, [x27, #-16]!
str q0, [x28, #53248]
