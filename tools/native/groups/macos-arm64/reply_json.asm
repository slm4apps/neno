; word p phr -1 b26
; word rd rtd -1 imm12
; word e endj -1 b26
movz w17, #32
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20], #16
sub x16, x20, #16
bl 16777216
sub x20, x20, #16
sub x27, x27, #16
add x9, x28, #3329
ldr x1, [x9, #8]
cbz x1, G_reply_json_n
b 16777224
G_reply_json_n:
