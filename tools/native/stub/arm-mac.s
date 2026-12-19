// start stub, macos-arm64. Entry: dyld calls it as main(argc, argv, envp): x2 = envp. System calls: svc #0x80, number in x16; the kernel calls the handler through the trampoline slot: x4 = ucontext.
.text
 adrp x9, 0
 movz x6, #0x100, lsl #32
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
 mov w3, #0x1042
 mov x4, #-1
 mov x5, #0
 mov x16, #197
 svc #0x80
 b.cc 6f
 sub x6, x6, x6, lsr #3
 lsr x1, x6, #20
 cbnz x1, again
 b fail
6: stp x0, x0, [sp, #40]
 add x1, x0, x6
 str x1, [sp, #272]
 adr x1, handler
 stp x1, x1, [sp, #-32]
 movz x2, #0x40, lsl #32
 str x2, [sp, #-16]
 mov x0, #5
 sub x1, sp, #32
 mov x2, #0
 mov x16, #46
 svc #0x80
 stp xzr, xzr, [sp, #-32]
 stp xzr, xzr, [sp, #-16]
 b 0
handler:
 ldr x2, [x4, #48]
 ldr x3, [x2, #168]
 ldr x4, [x3, #8]
 cbnz x4, other
 ldr x4, [x2, #208]
 ldr x5, [x2, #216]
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
 mov x16, #4
 svc #0x80
 mov x0, x3
 mov x16, #1
 svc #0x80
msg_mem: .ascii "@MM@"
msg_buf: .ascii "@MB@"
