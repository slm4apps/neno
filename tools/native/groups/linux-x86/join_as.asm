; word s0 slotq 0 dispq
; word p phr -1 rel32
mov r11d, 74
mov rsi, r9
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+16], rax
mov [r9+24], rcx
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+0], rax
mov [r9+8], rcx
add r9, 32
.byte 0xe8
.long 973078529
sub r9, 32
sub r15, 16
movups xmm0, [r15]
movups [r14+973078528], xmm0
