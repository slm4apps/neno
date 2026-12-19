; word p phr -1 b26
; word rd rtd -1 imm12
; word e endj -1 b26
movz w17, #33
mov x16, x20
bl 16777216
sub x27, x27, #16
add x9, x28, #3329
ldr x1, [x9, #8]
cbz x1, G_reply_empty_n
b 16777224
G_reply_empty_n:
