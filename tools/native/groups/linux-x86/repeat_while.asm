; word b blk -1 rel32
and r13, rbp
or r13, r10
mov ebp, 1
xor r10d, r10d
test r13, r13
jnz G_repeat_while_r
.byte 0xe9
.long 973078528
G_repeat_while_r:
