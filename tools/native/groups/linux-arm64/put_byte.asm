; word s slot 0 imm12
b G_put_byte_S
G_put_byte_trap: brk #70
G_put_byte_S:
ldp x0, x1, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
add x9, x28, #3328
ldp x4, x5, [x9]
cmp x0, #1
ccmp x2, #1, #0, eq
ccmp x4, #2, #0, eq
b.ne G_put_byte_trap
ldr x6, [x5]
cmp x1, x6
b.hs G_put_byte_trap
cmp x3, #255
b.hi G_put_byte_trap
add x5, x5, #8
strb w3, [x5, x1]
