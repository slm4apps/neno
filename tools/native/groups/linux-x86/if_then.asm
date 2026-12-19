; word f ifslot -1 disp
; word b blk -1 rel32
and r13, rbp
or r13, r10
mov ebp, 1
xor r10d, r10d
lea rax, [r14+973078528]
mov [rax], r13
test r13, r13
jnz G_if_then_r
.byte 0xe9
.long 973078529
G_if_then_r:
