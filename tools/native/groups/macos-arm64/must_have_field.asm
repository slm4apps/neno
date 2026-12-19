; word t0 text 0 adr
; word p phr -1 b26
; word rd rtd -1 imm12
; word e endj -1 b26
movz w17, #35
mov x0, #2
adr x1, #262144
stp x0, x1, [x20], #16
sub x16, x20, #16
bl 16777220
sub x20, x20, #16
sub x27, x27, #16
add x9, x28, #3330
ldr x1, [x9, #8]
cbz x1, G_must_have_field_n
b 16777228
G_must_have_field_n:
