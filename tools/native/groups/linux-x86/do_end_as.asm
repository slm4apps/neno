; word s slotq 0 dispq
lea rsi, [r8+16]
call qword ptr [r8]
mov r9, r8
movups xmm0, [r15-16]
sub r15, 16
movups [r14+973078528], xmm0
