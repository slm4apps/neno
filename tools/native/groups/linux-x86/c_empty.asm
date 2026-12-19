sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
xor r13d, r13d
cmp rax, 2
jne G_c_empty_d
cmp qword ptr [rcx], 0
sete r13b
G_c_empty_d:
