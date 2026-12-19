; word c cold -1 b26
ldp x0, x1, [x27, #-16]!
cmp x0, #1
b.ne G_log_pop_a
mov x16, x20
stp x0, x1, [x20], #16
bl 16777216
sub x20, x20, #16
ldp x0, x1, [x27, #-16]!
G_log_pop_a: mov x2, #0
cbz x0, G_log_pop_w
ldr x2, [x1], #8
G_log_pop_w:
mov x0, #1
mov x16, #4
svc #0x80
mov w9, #10
strb w9, [sp, #-16]!
mov x1, sp
mov x2, #1
mov x0, #1
mov x16, #4
svc #0x80
add sp, sp, #16
