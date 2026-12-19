; word c cold -1 rel32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
xor r13d, r13d
cmp rax, 1
jne G_c_at_least_k
cmp rdx, 1
jne G_c_at_least_k
cmp rsi, rcx
setge r13b
jmp G_c_at_least_d
G_c_at_least_k: mov [r9+0], rdx
mov [r9+8], rsi
mov [r9+16], rax
mov [r9+24], rcx
lea rdi, [rax+rdx*4]
mov qword ptr [r9+32], 1
mov [r9+40], rdi
mov rsi, r9
add r9, 48
.byte 0xe8
.long 973078528
sub r9, 48
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
xor r13d, r13d
test rcx, rcx
setne r13b
G_c_at_least_d:
