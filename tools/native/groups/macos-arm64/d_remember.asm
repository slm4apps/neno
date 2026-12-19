; word t text 0 adr
; word s slotq 1 q12
; word c cold -1 b26
adr x1, #262144
mov x0, #2
mov x16, x20
stp x0, x1, [x20], #16
bl 16777224
sub x20, x20, #16
ldr q0, [x27, #-16]!
str q0, [x28, #53264]
