; word p text 0 adr
; word h hnd -1 pg21
; word hl hndlo -1 lo12
; word r rt -1 imm12
b G_d_before_path_S
G_d_before_path_trap: brk #70
G_d_before_path_S:
mov x2, x25
add x25, x25, #48
cmp x25, x24
b.ls G_d_before_path_roomy
ldr x9, [x19, #8]
cbnz x9, G_d_before_path_trap
mov x9, x1
mov x10, x2
mov x11, x3
add x5, x25, #256, lsl #12
lsr x5, x5, #20
lsl x5, x5, #20
ldr x4, [x19, #16]
cmp x5, x4
b.hi G_d_before_path_trap
mov x0, x24
sub x1, x5, x24
mov x2, #3
mov w8, #226
svc #0
cbnz x0, G_d_before_path_trap
mov x24, x5
mov x1, x9
mov x2, x10
mov x3, x11
G_d_before_path_roomy:
mov x6, #3
str x6, [x2, #8]
stp xzr, xzr, [x2, #16]
adr x3, #262144
str x3, [x2, #16]
.inst 0x90000005 | ((262148 & 3) << 29) | ((262148 >> 2) << 5)
add x5, x5, #3330
str x5, [x2, #32]
add x9, x28, #3331
ldr x7, [x9, #8]
cbz x7, G_d_before_path_f
ldr x8, [x7]
str x8, [x2]
str x2, [x7]
b G_d_before_path_g
G_d_before_path_f: str x2, [x2]
G_d_before_path_g: mov x0, #1
stp x0, x2, [x9]
