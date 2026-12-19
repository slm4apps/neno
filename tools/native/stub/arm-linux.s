// start stub, linux-arm64. Entry: sp points at argc, argv, envp as the kernel leaves them.
.text
 adrp x9, 0
 ldr x0, [sp]
 add x2, sp, #8
 add x2, x2, x0, lsl #3
 add x2, x2, #8
 movz x6, #0x1000, lsl #32
1: ldr x3, [x2], #8
 cbz x3, 9f
 adr x7, 8f
 mov x4, x3
2: ldrb w5, [x7], #1
 cbz w5, 3f
 ldrb w8, [x4], #1
 cmp w5, w8
 b.eq 2b
 b 1b
3: mov x10, #0
4: ldrb w5, [x4], #1
 sub w5, w5, #48
 cmp w5, #9
 b.hi 5f
 mov x8, #10
 madd x10, x10, x8, x5
 lsr x8, x10, #44
 cbz x8, 4b
 b 9f
5: ldrb w5, [x4, #-1]
 bic w5, w5, #0x20
 mov x8, #0
 mov x11, #10
 cmp w5, #75
 csel x8, x11, x8, eq
 mov x11, #20
 cmp w5, #77
 csel x8, x11, x8, eq
 mov x11, #30
 cmp w5, #71
 csel x8, x11, x8, eq
 mov x11, #40
 cmp w5, #84
 csel x8, x11, x8, eq
 cbz x10, 9f
 lsl x11, x10, x8
 lsr x5, x11, x8
 cmp x5, x10
 b.ne 9f
 lsr x5, x11, #44
 cbnz x5, 9f
 add x11, x11, #0xff, lsl #12
 add x11, x11, #0xfff
 lsr x6, x11, #20
 lsl x6, x6, #20
 b 9f
8: .asciz "NENO_MAX_MEMORY="
 .p2align 2
9: mov sp, x9
again:
 mov x1, x6
 mov x0, #0
 mov x2, #0
 mov w3, #0x4022
 mov x4, #-1
 mov x5, #0
 mov x8, #222
 svc #0
 cmn x0, #4095
 b.cc 6f
 sub x6, x6, x6, lsr #3
 lsr x1, x6, #20
 cbnz x1, again
 b fail
6: stp x0, x0, [sp, #40]
 add x1, x0, x6
 str x1, [sp, #272]
 adr x1, handler
 mov x2, #4
 stp x1, x2, [sp, #-32]
 stp xzr, xzr, [sp, #-16]
 mov x0, #5
 sub x1, sp, #32
 mov x2, #0
 mov x3, #8
 mov x8, #134
 svc #0
 stp xzr, xzr, [sp, #-32]
 stp xzr, xzr, [sp, #-16]
 b 0
handler:
 ldr x3, [x2, #336]
 ldr x4, [x3, #8]
 cbnz x4, other
 ldr x4, [x2, #376]
 ldr x5, [x2, #384]
 cmp x5, x4
 b.ls other
fail:
 adr x1, msg_mem
 mov x2, #@LM@
 mov x3, #@EM@
 b out
other:
 adr x1, msg_buf
 mov x2, #@LB@
 mov x3, #@EB@
out:
 mov x0, #2
 mov x8, #64
 svc #0
 mov x0, x3
 mov x8, #94
 svc #0
msg_mem: .ascii "@MM@"
msg_buf: .ascii "@MB@"
