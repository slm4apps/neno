; word t0 text 0 rel32
; word s9 pslot -1 dispq
; word p phr -1 rel32
mov r11d, 116
mov rsi, r9
mov eax, 2
lea rcx, [rip+973078528]
mov [r9+0], rax
mov [r9+8], rcx
add r9, 16
.byte 0xe8
.long 973078530
sub r9, 16
sub r15, 16
movups xmm0, [r15]
movups [r14+973078529], xmm0
