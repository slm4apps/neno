; word c cold -1 rel32
.byte 0x0f, 0x1f, 0x40, 0x00
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
xor r13d, r13d
cmp rax, 1
jne G_c_not_equal_t
cmp rdx, 1
jne G_c_not_equal_t
cmp rcx, rsi
sete r13b
jmp G_c_not_equal_d
G_c_not_equal_t: cmp rax, 2
jne G_c_not_equal_k
cmp rdx, 2
jne G_c_not_equal_k
mov rdi, [rcx]
add rcx, 8
mov r11, [rsi]
add rsi, 8
cmp rdi, r11
jne G_c_not_equal_d
test rdi, rdi
jz G_c_not_equal_h
G_c_not_equal_l: mov rax, [rcx]
add rcx, 8
cmp rax, [rsi]
jne G_c_not_equal_d
add rsi, 8
sub rdi, 8
ja G_c_not_equal_l
G_c_not_equal_h: mov r13d, 1
jmp G_c_not_equal_d
G_c_not_equal_k: mov [r9+0], rdx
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
G_c_not_equal_d:
xor r13, 1
