; word h0 slotq 0 dispq
; word t1 text 1 rel32
; word p phr -1 rel32
mov r11d, 79
mov rsi, r9
mov eax, 2
movups xmm0, [r14+973078528]
movups [r9+0], xmm0
lea rcx, [rip+973078529]
mov [r9+16], rax
mov [r9+24], rcx
add r9, 32
.byte 0xe8
.long 973078530
sub r9, 32
sub r15, 16
movups xmm0, [r15]
movups [r14+973078528], xmm0
