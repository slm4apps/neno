; word t0 text 0 adr
; word h1 slotq 1 q12
; word p phr -1 b26
movz w17, #57
mov x0, #2
adr x1, #262144
stp x0, x1, [x20], #16
ldr q0, [x28, #53264]
str q0, [x20], #16
sub x16, x20, #32
bl 16777224
sub x20, x20, #32
