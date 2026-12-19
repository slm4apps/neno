; word f ifslot -1 disp
; word b blk -1 rel32
lea rax, [r14+973078528]
cmp qword ptr [rax], 0
je G_otherwise_then_r
.byte 0xe9
.long 973078529
G_otherwise_then_r:
