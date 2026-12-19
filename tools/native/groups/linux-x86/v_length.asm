; word c cold -1 rel32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
cmp rax, 1
jne G_v_length_a
mov [r9+0], rax
mov [r9+8], rcx
mov rsi, r9
add r9, 16
.byte 0xe8
.long 973078528
sub r9, 16
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
G_v_length_a: cmp rax, 2
jne G_v_length_z
mov rcx, [rcx]
G_v_length_z: mov eax, 1
mov [r15], rax
mov [r15+8], rcx
add r15, 16
