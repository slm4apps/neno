; word a slot 0 imm12
; word b slot 1 imm12
; word c cold -1 b26
b G_copy_bytes_S
G_copy_bytes_trap: brk #70
G_copy_bytes_S:
ldp x0, x1, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
ldp x4, x5, [x27, #-16]!
add x9, x28, #3328
ldp x6, x7, [x9]
add x10, x28, #3329
ldp x8, x9, [x10]
cmp x6, #1
b.ne G_copy_bytes_q
stp x0, x1, [x27], #16
stp x2, x3, [x27], #16
stp x4, x5, [x27], #16
stp x8, x9, [x27], #16
mov x16, x20
stp x6, x7, [x20], #16
bl 16777224
sub x20, x20, #16
ldp x6, x7, [x27, #-16]!
ldp x8, x9, [x27, #-16]!
ldp x4, x5, [x27, #-16]!
ldp x2, x3, [x27, #-16]!
ldp x0, x1, [x27, #-16]!
G_copy_bytes_q: cmp x0, #1
ccmp x2, #1, #0, eq
ccmp x4, #1, #0, eq
ccmp x6, #2, #0, eq
ccmp x8, #2, #0, eq
b.ne G_copy_bytes_trap
ldr x10, [x7], #8
ldr x11, [x9], #8
cmp x5, x10
b.hi G_copy_bytes_trap
sub x12, x10, x5
cmp x3, x12
b.hi G_copy_bytes_trap
cmp x5, x11
b.hi G_copy_bytes_trap
sub x12, x11, x5
cmp x1, x12
b.hi G_copy_bytes_trap
add x7, x7, x3
add x9, x9, x1
cmp x9, x7
b.hi G_copy_bytes_k
G_copy_bytes_f: cbz x5, G_copy_bytes_e
ldrb w2, [x7], #1
strb w2, [x9], #1
sub x5, x5, #1
b G_copy_bytes_f
G_copy_bytes_k: add x7, x7, x5
add x9, x9, x5
G_copy_bytes_g: cbz x5, G_copy_bytes_e
ldrb w2, [x7, #-1]!
strb w2, [x9, #-1]!
sub x5, x5, #1
b G_copy_bytes_g
G_copy_bytes_e:
