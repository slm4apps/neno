; word s slot 0 imm12
; word h hid -1 imm12
; word b blk -1 b26
; word p phr -1 b26
; word q phr -1 b26
; loop G_for_range_top
b G_for_range_S
G_for_range_trap: brk #70
G_for_range_S:
ldp x0, x1, [x27, #-16]
cmp x0, #1
b.eq G_for_range_a
mov x16, x20
stp x0, x1, [x20], #16
bl 16777228
sub x20, x20, #16
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x27, #-16]
G_for_range_a: ldp x0, x1, [x27, #-32]
cmp x0, #1
b.eq G_for_range_g
mov x16, x20
stp x0, x1, [x20], #16
bl 16777232
sub x20, x20, #16
ldp x0, x1, [x27, #-16]!
stp x0, x1, [x27, #-32]
G_for_range_g: ldp x0, x1, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
cmp x0, #1
ccmp x2, #1, #0, eq
b.ne G_for_range_trap
add x9, x28, #3329
sub x3, x3, #1
str x3, [x9]
str x1, [x9, #16]
G_for_range_top: add x9, x28, #3329
ldr x3, [x9]
ldr x1, [x9, #16]
add x3, x3, #1
str x3, [x9]
cmp x3, x1
b.le G_for_range_r
b 16777224
G_for_range_r: add x10, x28, #3328
mov x0, #1
stp x0, x3, [x10]
