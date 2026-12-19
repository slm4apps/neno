; word s slot 0 imm12
b G_make_buffer_S
G_make_buffer_trap: brk #70
G_make_buffer_S:
ldp x0, x1, [x27, #-16]!
cmp x0, #1
b.ne G_make_buffer_trap
lsr x4, x1, #47
cbnz x4, G_make_buffer_trap
mov x2, x25
add x3, x1, #23
and x3, x3, #-16
add x25, x25, x3
cmp x25, x24
b.ls G_make_buffer_roomy
ldr x9, [x19, #8]
cbnz x9, G_make_buffer_trap
mov x9, x1
mov x10, x2
mov x11, x3
add x5, x25, #256, lsl #12
lsr x5, x5, #20
lsl x5, x5, #20
ldr x4, [x19, #16]
cmp x5, x4
b.hi G_make_buffer_trap
mov x0, x24
sub x1, x5, x24
mov x2, #3
mov w8, #226
svc #0
cbnz x0, G_make_buffer_trap
mov x24, x5
mov x1, x9
mov x2, x10
mov x3, x11
G_make_buffer_roomy:
str x1, [x2]
mov x1, x2
mov x0, #2
add x9, x28, #3328
stp x0, x1, [x9]
