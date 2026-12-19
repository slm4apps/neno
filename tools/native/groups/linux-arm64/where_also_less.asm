; word t0 text 0 adr
; word p phr -1 b26
movz w17, #135
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20], #16
mov x0, #2
adr x1, #262144
stp x0, x1, [x20], #16
sub x16, x20, #32
bl 16777220
sub x20, x20, #32
sub x27, x27, #16
