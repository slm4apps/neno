; word f ifslot -1 imm12
; word b blk -1 b26
add x9, x28, #3328
ldr x10, [x9]
cbz x10, G_otherwise_then_r
b 16777220
G_otherwise_then_r:
