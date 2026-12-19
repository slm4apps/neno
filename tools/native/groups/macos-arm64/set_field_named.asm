; word h0 slotq 0 q12
; word p phr -1 b26
; word rd rtd -1 imm12
; word e endj -1 b26
movz w17, #128
mov x16, x20
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20, #16]
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20, #0]
ldr q0, [x28, #53248]
str q0, [x20, #32]
add x20, x20, #48
bl 16777220
sub x20, x20, #48
ldr q0, [x27, #-16]!
str q0, [x28, #53248]
add x9, x28, #3330
ldr x1, [x9, #8]
cbz x1, G_set_field_named_n
b 16777228
G_set_field_named_n:
