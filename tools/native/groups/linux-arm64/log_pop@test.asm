; word c cold -1 b26
ldp x0, x1, [x27, #-16]!
cmp x0, #1
b.ne G_log_pop_test_a
mov x16, x20
stp x0, x1, [x20], #16
bl 16777216
sub x20, x20, #16
ldp x0, x1, [x27, #-16]!
G_log_pop_test_a: mov x2, #0
cbz x0, G_log_pop_test_w
ldr x2, [x1], #8
G_log_pop_test_w:
G_log_pop_test_l: cbz x2, G_log_pop_test_n
ldrb w3, [x1], #1
strb w3, [x29], #1
sub x2, x2, #1
b G_log_pop_test_l
G_log_pop_test_n: mov w3, #10
strb w3, [x29], #1
