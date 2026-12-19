; word p phrb 0 b26
; word s slot 1 imm12
b G_make_stack_for_S
G_make_stack_for_trap: brk #70
G_make_stack_for_S:
ldp x0, x1, [x27, #-16]!
cmp x0, #1
b.ne G_make_stack_for_trap
mov x2, x25
add x3, x1, #15
and x3, x3, #-16
add x25, x25, x3
add x25, x25, #16
cmp x25, x24
b.ls G_make_stack_for_roomy
ldr x9, [x19, #8]
cbnz x9, G_make_stack_for_trap
mov x9, x1
mov x10, x2
mov x11, x3
add x5, x25, #256, lsl #12
lsr x5, x5, #20
lsl x5, x5, #20
ldr x4, [x19, #16]
cmp x5, x4
b.hi G_make_stack_for_trap
mov x0, x24
sub x1, x5, x24
mov x2, #3
mov w8, #226
svc #0
cbnz x0, G_make_stack_for_trap
mov x24, x5
mov x1, x9
mov x2, x10
mov x3, x11
G_make_stack_for_roomy:
add x4, x2, #16
lsr x5, x3, #3
and x5, x5, #-16
add x6, x4, x5
add x7, x6, x5
add x14, x4, x3
add x9, x4, x5, lsl #2
sub x10, x6, #112
str x10, [x2]
str xzr, [x2, #8]
mov x11, #1
mov x12, #0
stp x2, x7, [x10]
stp x12, x11, [x10, #16]
stp x12, x14, [x10, #32]
stp x9, x12, [x10, #48]
stp x6, x28, [x10, #64]
stp x12, x12, [x10, #80]
adr x13, G_make_stack_for_pad
str x13, [x10, #96]
mov x0, #1
mov x1, x2
add x9, x28, #3329
stp x0, x1, [x9]
b G_make_stack_for_end
G_make_stack_for_pad: ldp x19, x20, [sp]
ldp x21, x22, [sp, #16]
ldp x23, x24, [sp, #32]
ldp x25, x26, [sp, #48]
ldp x27, x28, [sp, #64]
add sp, sp, #112
mov x16, x20
bl 16777216
ldr x11, [x19, #8]
ldr x12, [x11]
mov sp, x12
ldr x13, [sp, #96]
br x13
G_make_stack_for_end:
