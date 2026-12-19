; word s slot 0 disp
jmp G_put_byte_S
G_put_byte_trap: int3
G_put_byte_S:
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
lea r11, [r14+973078528]
mov rdi, [r11]
mov r11, [r11+8]
cmp rax, 1
jne G_put_byte_trap
cmp rdx, 1
jne G_put_byte_trap
cmp rdi, 2
jne G_put_byte_trap
cmp rcx, [r11]
jae G_put_byte_trap
cmp rsi, 255
ja G_put_byte_trap
mov [r11+rcx+8], sil
