; word s slot 0 disp
; word c cold -1 rel32
sub r15, 16
mov rax, [r15]
mov rcx, [r15+8]
sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
cmp rax, 1
jne G_divided_by_as_k
cmp rdx, 1
jne G_divided_by_as_k
test rcx, rcx
jz G_divided_by_as_k
cmp rcx, -1
je G_divided_by_as_k
mov rax, rsi
cqo
idiv rcx
test rdx, rdx
jz G_divided_by_as_ok
mov eax, 1
mov edx, 1
jmp G_divided_by_as_k
G_divided_by_as_ok: mov r11, rax
mov eax, 1
jmp G_divided_by_as_st
G_divided_by_as_k: mov [r9+0], rdx
mov [r9+8], rsi
mov [r9+16], rax
mov [r9+24], rcx
lea rdi, [rax+rdx*4]
mov qword ptr [r9+32], 1
mov [r9+40], rdi
mov rsi, r9
add r9, 48
.byte 0xe8
.long 973078529
sub r9, 48
sub r15, 16
mov rax, [r15]
mov r11, [r15+8]
G_divided_by_as_st: lea rdx, [r14+973078528]
mov [rdx], rax
mov [rdx+8], r11
