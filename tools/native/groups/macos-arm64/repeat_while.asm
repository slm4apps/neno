; word b blk -1 b26
and x26, x26, x22
orr x26, x26, x23
mov x22, #1
mov x23, #0
cbnz x26, G_repeat_while_r
b 16777216
G_repeat_while_r:
