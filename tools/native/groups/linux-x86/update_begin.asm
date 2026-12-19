; word h0 slotq 0 dispq
; word p phr -1 rel32
mov r11d, 42
mov rsi, r9
movups xmm0, [r14+973078528]
movups [r9+0], xmm0
add r9, 16
.byte 0xe8
.long 973078529
sub r9, 16
sub r15, 16
