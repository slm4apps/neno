xor eax, eax
xor ecx, ecx
mov [r15], rax
mov [r15+8], rcx
add r15, 16
mov r11, [rsp+56]
mov rsi, r11
shr rsi, 32
jz G_end_of_body_gk
mov r11d, r11d
mov rdx, [rsp]
add rdx, r11
lea rdi, [r14+r11]
add rsi, rdi
G_end_of_body_gl: movups xmm0, [rdi]
add rdi, 16
movups [rdx], xmm0
add rdx, 16
cmp rdi, rsi
jb G_end_of_body_gl
G_end_of_body_gk: mov rax, [r15-16]
mov rcx, [r15-8]
mov rdx, [rsp+16]
cmp rax, 2
jne G_end_of_body_b
cmp rcx, rdx
jb G_end_of_body_b
mov rsi, [rcx]
add rsi, 23
and rsi, -16
mov rdi, rdx
lea r11, [rdx+rsi]
cmp rcx, rdx
mov [r15-8], rdx
je G_end_of_body_c
G_end_of_body_a: mov rax, [rcx]
add rcx, 8
mov [rdi], rax
add rdi, 8
cmp rdi, r11
jb G_end_of_body_a
G_end_of_body_c: mov rdx, r11
G_end_of_body_b: mov rcx, r12
sub rcx, rdx
jbe G_end_of_body_x
mov rdi, rdx
shr rcx, 3
xor eax, eax
rep stosq
G_end_of_body_x: mov r12, rdx
mov r14, [rsp]
mov r9, [rsp+24]
mov r8, [rsp+32]
mov rbp, [rsp+40]
mov r10, [rsp+48]
add rsp, 64
ret
