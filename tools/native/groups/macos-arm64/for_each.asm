; word s slot 0 imm12
; word l slot 1 imm12
; word h hid -1 imm12
; word b blk -1 b26
; word c cold -1 b26
; word d cold2 -1 b26
; loop G_for_each_top
add x9, x28, #3329
ldp x0, x1, [x9]
cmp x0, #2
b.eq G_for_each_k
b 16777228
G_for_each_k: add x9, x28, #3330
stp x0, x1, [x9]
mov x2, #1
stp x2, xzr, [x9, #16]
G_for_each_top: add x9, x28, #3330
ldp x0, x1, [x9]
ldp x2, x3, [x9, #16]
mov x16, x20
stp x0, x1, [x20], #16
stp x2, x3, [x20], #16
bl 16777232
sub x20, x20, #32
ldp x0, x1, [x27, #-16]!
add x9, x28, #3330
stp x0, x1, [x9, #32]
cbz x1, G_for_each_e
ldp x0, x1, [x9]
ldp x2, x3, [x9, #16]
mov x16, x20
stp x0, x1, [x20], #16
stp x2, x3, [x20], #16
bl 16777236
sub x20, x20, #32
ldp x0, x1, [x27, #-16]!
add x10, x28, #3328
stp x0, x1, [x10]
add x9, x28, #3330
ldr x2, [x9, #40]
str x2, [x9, #24]
b G_for_each_x
G_for_each_e: b 16777228
G_for_each_x:
