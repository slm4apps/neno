sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
mov [r9], rax
mov [r9+8], rcx
add r9, 16
