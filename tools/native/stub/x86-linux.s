// start stub, linux-x86. Entry: rsp points at argc, argv, envp as the kernel leaves them (kept in r11 while the stack pointer is moved to the start frame).
.intel_syntax noprefix
.text
 mov r11, rsp
 lea rsp, [rip+0]
 mov rax, [r11]
 lea rsi, [r11+rax*8+16]
 mov rbx, 0x100000000000
1: mov rdi, [rsi]
 add rsi, 8
 test rdi, rdi
 jz 9f
 lea rcx, [rip+8f]
2: mov al, [rcx]
 inc rcx
 test al, al
 jz 3f
 cmp al, [rdi]
 jne 1b
 inc rdi
 jmp 2b
3: xor edx, edx
4: movzx eax, byte ptr [rdi]
 inc rdi
 sub eax, 48
 cmp eax, 9
 ja 5f
 imul rdx, rdx, 10
 add rdx, rax
 mov rax, rdx
 shr rax, 44
 jz 4b
 jmp 9f
5: movzx eax, byte ptr [rdi-1]
 and eax, 0xDF
 xor ecx, ecx
 mov esi, 10
 cmp eax, 75
 cmove ecx, esi
 mov esi, 20
 cmp eax, 77
 cmove ecx, esi
 mov esi, 30
 cmp eax, 71
 cmove ecx, esi
 mov esi, 40
 cmp eax, 84
 cmove ecx, esi
 test rdx, rdx
 jz 9f
 mov rax, rdx
 shl rax, cl
 mov rsi, rax
 shr rsi, cl
 cmp rsi, rdx
 jne 9f
 mov rsi, rax
 shr rsi, 44
 jnz 9f
 add rax, 0xfffff
 shr rax, 20
 shl rax, 20
 mov rbx, rax
 jmp 9f
8: .asciz "NENO_MAX_MEMORY="
9:
Lagain:
 xor edi, edi
 mov rsi, rbx
 xor edx, edx
 mov r10d, 0x4022
 mov r8, -1
 xor r9d, r9d
 mov eax, 9
 syscall
 cmp rax, -4096
 jbe 6f
 mov rax, rbx
 shr rax, 3
 sub rbx, rax
 mov rax, rbx
 shr rax, 20
 jnz Lagain
 jmp Lfail
6: mov [rsp+8], rax
 mov [rsp+0x30], rax
 add rbx, rax
 mov [rsp+0x110], rbx
 lea rax, [rip+Lhandler]
 mov [rsp-32], rax
 mov qword ptr [rsp-24], 0x4000004
 mov [rsp-16], rax
 mov qword ptr [rsp-8], 0
 mov edi, 5
 lea rsi, [rsp-32]
 xor edx, edx
 mov r10d, 8
 mov eax, 13
 syscall
 xor eax, eax
 mov [rsp-32], rax
 mov [rsp-24], rax
 mov [rsp-16], rax
 mov [rsp-8], rax
 .byte 0xe9, 0, 0, 0, 0
Lhandler:
 mov rax, [rdx+160]
 shr rax, 32
 jnz Lother
 mov rax, [rdx+72]
 cmp rax, [rdx+128]
 jbe Lother
Lfail:
 lea rsi, [rip+Lmsg_mem]
 mov edx, @LM@
 mov r8d, @EM@
 jmp Lout
Lother:
 lea rsi, [rip+Lmsg_buf]
 mov edx, @LB@
 mov r8d, @EB@
Lout:
 mov edi, 2
 mov eax, 1
 syscall
 mov edi, r8d
 mov eax, 231
 syscall
Lmsg_mem: .ascii "@MM@"
Lmsg_buf: .ascii "@MB@"
