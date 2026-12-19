; word t0 text 0 rel32
; word h1 slotq 1 dispq
; word p phr -1 rel32
mov r11d, 57
mov rsi, r9
mov eax, 2
lea rcx, [rip+973078528]
mov [r9+0], rax
mov [r9+8], rcx
movups xmm0, [r14+973078529]
movups [r9+16], xmm0
add r9, 32
.byte 0xe8
.long 973078530
sub r9, 32
