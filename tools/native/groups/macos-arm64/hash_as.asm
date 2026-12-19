; word s0 slotq 0 q12
; word p phr -1 b26
movz w17, #46
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20], #16
sub x16, x20, #16
bl 16777220
sub x20, x20, #16
ldr q0, [x27, #-16]!
str q0, [x28, #53248]
