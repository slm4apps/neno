; word p phr -1 b26
movz w17, #145
mov x16, x20
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20, #16]
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x20, #0]
add x20, x20, #32
bl 16777216
sub x20, x20, #32
sub x27, x27, #16
