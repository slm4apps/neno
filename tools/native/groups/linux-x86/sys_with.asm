sub r15, 16
mov rdx, [r15]
mov rsi, [r15+8]
mov [r9], rdx
mov [r9+8], rsi
add r9, 16
