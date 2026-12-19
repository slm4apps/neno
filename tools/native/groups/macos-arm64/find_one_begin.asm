; word t0 text 0 adr
; word t1 text 1 adr
; word t2 text 2 adr
; word p phr -1 b26
movz w17, #36
mov x0, #2
adr x1, #262144
stp x0, x1, [x20], #16
adr x1, #262148
stp x0, x1, [x20], #16
adr x1, #262152
stp x0, x1, [x20], #16
sub x16, x20, #48
bl 16777228
sub x20, x20, #48
sub x27, x27, #16
