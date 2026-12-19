b G_stop_with_status_S
G_stop_with_status_trap: brk #70
G_stop_with_status_S:
ldp x4, x5, [x27, #-16]!
ldp x0, x1, [x27, #-16]!
cmp x0, #2
b.ne G_stop_with_status_trap
ldr x2, [x1], #8
mov x0, #2
mov x16, #4
svc #0x80
mov x0, #1
cmp x4, #1
b.ne G_stop_with_status_e
sub x6, x5, #1
cmp x6, #254
csel x0, x5, x0, ls
G_stop_with_status_e: mov x16, #1
svc #0x80
