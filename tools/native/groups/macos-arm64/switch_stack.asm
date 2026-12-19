; word a slot 0 imm12
; word b slot 1 imm12
add x9, x28, #3328
ldr x10, [x9, #8]
add x9, x28, #3329
ldr x11, [x9, #8]
str x10, [x11, #8]
stp x19, x20, [sp, #-112]!
stp x21, x22, [sp, #16]
stp x23, x24, [sp, #32]
stp x25, x26, [sp, #48]
stp x27, x28, [sp, #64]
stp x29, x30, [sp, #80]
adr x12, G_switch_stack_c
str x12, [sp, #96]
mov x12, sp
str x12, [x10]
ldr x12, [x11]
mov sp, x12
ldr x13, [sp, #96]
br x13
G_switch_stack_c: ldp x19, x20, [sp]
ldp x21, x22, [sp, #16]
ldp x23, x24, [sp, #32]
ldp x25, x26, [sp, #48]
ldp x27, x28, [sp, #64]
ldp x29, x30, [sp, #80]
add sp, sp, #112
