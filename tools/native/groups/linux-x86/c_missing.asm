sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
xor r13d, r13d
test rax, rax
sete r13b
