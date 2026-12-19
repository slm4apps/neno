; word c cold -1 rel32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
cmp rax, 1
jne G_log_pop_a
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
G_log_pop_a: xor edx, edx
test rax, rax
jz G_log_pop_w
mov rdx, [rcx]
add rcx, 8
G_log_pop_w: mov rsi, rcx
mov edi, 1
mov eax, 1
syscall
push 10
mov rsi, rsp
mov edx, 1
mov edi, 1
mov eax, 1
syscall
add rsp, 8
