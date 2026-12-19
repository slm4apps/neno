; word h0 slotq 0 q12
; word p phr -1 b26
; word rd rtd -1 imm12
; word e endj -1 b26
movz w17, #44
ldr q0, [x28, #53248]
str q0, [x20], #16
sub x16, x20, #16
bl 16777220
sub x20, x20, #16
sub x27, x27, #16
movi v0.2d, #0
str q0, [x28, #53248]
add x9, x28, #3330
ldr x1, [x9, #8]
cbz x1, G_remove_held_n
b 16777228
G_remove_held_n:
