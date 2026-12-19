; word h0 slotq 0 dispq
; word t1 text 1 rel32
; word p phr -1 rel32
mov r11d, 49
mov rsi, r9
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9+0], rax
mov [r9+8], rcx
mov eax, 2
movups xmm0, [r14+973078528]
movups [r9+16], xmm0
lea rcx, [rip+973078529]
mov [r9+32], rax
mov [r9+40], rcx
add r9, 48
.byte 0xe8
.long 973078530
sub r9, 48
sub r15, 16
movups xmm0, [r15]
movups [r14+973078528], xmm0
