; word h0 slotq 0 dispq
; word p phr -1 rel32
mov r11d, 127
mov rsi, r9
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+0], rax
mov [r9+8], rcx
movups xmm0, [r14+973078528]
movups [r9+16], xmm0
add r9, 32
.byte 0xe8
.long 973078529
sub r9, 32
