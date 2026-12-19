; word a slot 0 disp
; word b slot 1 disp
; word c cold -1 rel32
jmp G_copy_bytes_S
G_copy_bytes_trap: int3
G_copy_bytes_S:
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
sub r15, 16
mov rdi, [r15]
mov r11, [r15+8]
push r8
push r10
push rbp
lea r8, [r14+973078528]
mov r10, [r8]
mov rbp, [r8+8]
cmp r10, 1
jne G_copy_bytes_q
mov [r15], rax
mov [r15+8], rcx
mov [r15+16], rdx
mov [r15+24], rsi
mov [r15+32], rdi
mov [r15+40], r11
add r15, 48
mov [r9+0], r10
mov [r9+8], rbp
mov rsi, r9
add r9, 16
.byte 0xe8
.long 973078530
sub r9, 16
sub r15, 16
mov r10, [r15]
mov rbp, [r15+8]
sub r15, 48
mov rax, [r15]
mov rcx, [r15+8]
mov rdx, [r15+16]
mov rsi, [r15+24]
mov rdi, [r15+32]
mov r11, [r15+40]
G_copy_bytes_q: cmp rax, 1
jne G_copy_bytes_trap
cmp rdx, 1
jne G_copy_bytes_trap
cmp rdi, 1
jne G_copy_bytes_trap
cmp r10, 2
jne G_copy_bytes_trap
lea r8, [r14+973078529]
cmp qword ptr [r8], 2
jne G_copy_bytes_trap
mov r8, [r8+8]
mov rax, [rbp]
cmp r11, rax
ja G_copy_bytes_trap
sub rax, r11
cmp rsi, rax
ja G_copy_bytes_trap
mov rax, [r8]
cmp r11, rax
ja G_copy_bytes_trap
sub rax, r11
cmp rcx, rax
ja G_copy_bytes_trap
lea rsi, [rbp+rsi+8]
lea rdi, [r8+rcx+8]
mov rcx, r11
cmp rdi, rsi
ja G_copy_bytes_k
rep movsb
jmp G_copy_bytes_e
G_copy_bytes_k: std
lea rsi, [rsi+rcx-1]
lea rdi, [rdi+rcx-1]
rep movsb
cld
G_copy_bytes_e: pop rbp
pop r10
pop r8
