; word s0 slotq 0 q12
; word t1 text 1 adr
; word t2 text 2 adr
; word t3 text 3 adr
; word h4 slotq 4 q12
; word p phr -1 b26
movz w17, #83
mov x0, #2
adr x1, #262148
stp x0, x1, [x20], #16
adr x1, #262152
stp x0, x1, [x20], #16
adr x1, #262156
stp x0, x1, [x20], #16
ldr q0, [x28, #53312]
str q0, [x20], #16
sub x16, x20, #64
bl 16777236
sub x20, x20, #64
ldr q0, [x27, #-16]!
str q0, [x28, #53248]
