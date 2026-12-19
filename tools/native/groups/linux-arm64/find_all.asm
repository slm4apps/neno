; word s0 slotq 0 q12
; word t1 text 1 adr
; word p phr -1 b26
movz w17, #38
mov x0, #2
adr x1, #262148
stp x0, x1, [x20], #16
sub x16, x20, #16
bl 16777224
sub x20, x20, #16
ldr q0, [x27, #-16]!
str q0, [x28, #53248]
