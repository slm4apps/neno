b G_fail_with_S
G_fail_with_trap: brk #70
G_fail_with_S:
ldp x0, x1, [x27, #-16]!
cmp x0, #2
b.ne G_fail_with_trap
ldr x2, [x1], #8
mov x0, #2
mov x16, #4
svc #0x80
mov w0, #1
mov x16, #1
svc #0x80
