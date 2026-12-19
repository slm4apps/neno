; word t0 text 0 adr
; word h1 slotq 1 q12
; word p phr -1 b26
; word rd rtd -1 imm12
; word e endj -1 b26
movz w17, #71
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20], #16
mov x0, #2
adr x1, #262144
stp x0, x1, [x20], #16
ldr q0, [x28, #53264]
str q0, [x20], #16
sub x16, x20, #48
bl 16777224
sub x20, x20, #48
ldr q0, [x27, #-16]!
str q0, [x28, #53264]
add x9, x28, #3331
ldr x1, [x9, #8]
cbz x1, G_set_field_n
b 16777232
G_set_field_n:
