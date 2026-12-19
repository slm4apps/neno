; word f ifslot -1 imm12
; word b blk -1 b26
and x26, x26, x22
orr x26, x26, x23
mov x22, #1
mov x23, #0
add x9, x28, #3328
str x26, [x9]
cbnz x26, G_if_then_r
b 16777220
G_if_then_r:
