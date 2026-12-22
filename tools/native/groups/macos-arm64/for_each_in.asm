; word s slot 0 imm12
; word h hid -1 imm12
; word b blk -1 b26
; loop G_for_each_in_top
b G_for_each_in_S
G_for_each_in_trap: brk #70
G_for_each_in_S:
ldp x0, x1, [x27, #-16]!
cbz x0, G_for_each_in_end
cmp x0, #2
b.ne G_for_each_in_trap
add x9, x28, #3329
str x1, [x9]
str xzr, [x9, #16]
G_for_each_in_top: add x9, x28, #3329
ldr x1, [x9]
ldr x3, [x9, #16]
ldr x4, [x1]
cmp x3, x4
b.lo G_for_each_in_r
G_for_each_in_end: b 16777224
G_for_each_in_r: add x4, x1, #8
ldrb w5, [x4, x3]
add x3, x3, #1
str x3, [x9, #16]
add x10, x28, #3328
mov x0, #1
stp x0, x5, [x10]
