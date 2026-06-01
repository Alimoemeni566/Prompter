; Sintax OS - 64-bit Optimized Kernel
; Boot Loader with Long Mode Setup

[org 0x7c00]
[bits 16]

; ========== آفست‌ها و ثابت‌ها ==========
KERNEL_OFFSET equ 0x100000    ; بارگذاری کرنل در 1MB
PML4_OFFSET  equ 0x9000       ; Page Map Level 4
PDP_OFFSET   equ 0xA000       ; Page Directory Pointer
PD_OFFSET    equ 0xB000        ; Page Directory
PT_OFFSET    equ 0xC000        ; Page Table (اولین 2MB)

; ========== شروع در حالت 16-bit Real Mode ==========
start:
    ; تنظیم سگمنت‌ها
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7c00
    
    ; پاک کردن صفحه
    mov ah, 0x00
    mov al, 0x03
    int 0x10
    
    ; نمایش پیام بوت
    mov si, boot_msg
    call print_string_16
    
    ; بارگذاری GDT (Global Descriptor Table)
    call load_gdt
    
    ; فعال کردن A20 (دسترسی به حافظه بالای 1MB)
    call enable_a20
    
    ; راه‌اندازی paging و long mode
    call setup_long_mode
    
    ; پرش به حالت 64-bit
    jmp CODE_SEG:start_64bit
    
; ========== توابع حالت 16-bit ==========
print_string_16:
    mov ah, 0x0e
    .loop:
        lodsb
        cmp al, 0
        je .done
        int 0x10
        jmp .loop
    .done:
        ret

load_gdt:
    lgdt [gdt_descriptor]
    ret

enable_a20:
    in al, 0x92
    or al, 2
    out 0x92, al
    ret

setup_long_mode:
    ; تنظیم صفحات (Paging)
    call setup_paging
    
    ; فعال کردن PAE (Physical Address Extension)
    mov eax, cr4
    or eax, 1 << 5
    mov cr4, eax
    
    ; بارگذاری PML4
    mov eax, PML4_OFFSET
    mov cr3, eax
    
    ; فعال کردن EFER.LME (Long Mode Enable)
    mov ecx, 0xC0000080
    rdmsr
    or eax, 1 << 8
    wrmsr
    
    ; فعال کردن paging
    mov eax, cr0
    or eax, 1 << 31
    mov cr0, eax
    ret

setup_paging:
    ; پاک کردن صفحات (زیرو کردن)
    mov edi, PML4_OFFSET
    mov ecx, 0x2000
    xor eax, eax
    rep stosd
    
    ; تنظیم PML4 (1 ورودی)
    mov dword [PML4_OFFSET], PDP_OFFSET + 0x03  ; Present + Write
    
    ; تنظیم PDP (1 ورودی)
    mov dword [PDP_OFFSET], PD_OFFSET + 0x03
    
    ; تنظیم PD (512 ورودی برای 2MB pages)
    mov edi, PD_OFFSET
    mov ebx, 0x83      ; 2MB page, Present + Write + Huge
    mov ecx, 512
    .fill_pd:
        mov dword [edi], ebx
        add ebx, 0x200000   ; +2MB
        add edi, 8
        loop .fill_pd
    
    ret

; ========== GDT برای 64-bit ==========
gdt_start:
    dq 0x0    ; null descriptor
gdt_code:
    dw 0xFFFF
    dw 0x0
    db 0x0
    db 0b10011010
    db 0b10101111
    db 0x0
gdt_data:
    dw 0xFFFF
    dw 0x0
    db 0x0
    db 0b10010010
    db 0b10101111
    db 0x0
gdt_end:

gdt_descriptor:
    dw gdt_end - gdt_start - 1
    dd gdt_start

CODE_SEG equ gdt_code - gdt_start
DATA_SEG equ gdt_data - gdt_start

; ========== پیام‌ها ==========
boot_msg db 0x0d, 0x0a, '[Sintax OS] Booting 64-bit mode...', 0x0d, 0x0a, 0

times 510-($-$$) db 0
dw 0xaa55

; ========== بخش 64-bit (واقعی) ==========
[bits 64]

start_64bit:
    ; تنظیم سگمنت‌ها
    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov ss, ax
    
    ; تنظیم پشته (64-bit)
    mov rsp, 0x90000
    mov rbp, rsp
    
    ; پاک کردن صفحه و نمایش هدر
    call clear_screen_64
    
    mov rsi, sintax_header
    call print_string_64
    
    ; راه‌اندازی مدیریت وقفه (IDT ساده)
    call setup_idt
    
    ; راه‌اندازی تایمر PIT (برای multitasking)
    call setup_timer
    
    ; حلقه اصلی فرماندهی
    call kernel_main_64
    
    ; توقف (نباید به اینجا برسد)
    cli
    hlt

; ========== توابع 64-bit بهینه ==========

; بهینه: پاک کردن سریع صفحه (با استفاده از rep stosq)
clear_screen_64:
    mov rdi, 0xB8000          ; آدرس VRAM
    mov rax, 0x0720072007200720  ; کاراکتر فضای سفید
    mov rcx, 1000             ; 80*25 = 2000 کاراکتر / 2 = 1000 qword
    rep stosq
    ; تنظیم مکان‌نمای صفحه
    mov byte [cursor_x], 0
    mov byte [cursor_y], 0
    ret

; بهینه: چاپ رشته با کش کردن آدرس‌ها
print_string_64:
    push rax
    push rcx
    push rdx
    
    mov rcx, rsi             ; آدرس رشته
    mov rdx, [cursor_y]      ; ردیف فعلی
    imul rdx, 160            ; ردیف * 160 (2 بایت در هر کاراکتر * 80)
    add rdx, [cursor_x]
    shl rdx, 1               ; ضرب در 2 برای offset بایت
    
    .loop:
        mov al, [rcx]
        cmp al, 0
        je .done
        cmp al, 0x0a         ; newline؟
        je .newline
        mov [0xB8000 + rdx], al
        mov byte [0xB8000 + rdx + 1], 0x07  ; رنگ سفید
        add rdx, 2
        add byte [cursor_x], 1
        inc rcx
        jmp .loop
        
    .newline:
        inc byte [cursor_y]
        mov byte [cursor_x], 0
        mov rdx, [cursor_y]
        imul rdx, 160
        inc rcx
        jmp .loop
        
    .done:
        mov [screen_offset], rdx
        pop rdx
        pop rcx
        pop rax
        ret

; تابع چاپ عدد 64-bit (بهینه با عملیات بیتی)
print_number_64:
    push rax
    push rbx
    push rcx
    push rdx
    
    mov rcx, 10
    mov rbx, buffer_end
    dec rbx
    mov byte [rbx], 0
    
    .loop:
        xor rdx, rdx
        div rcx
        add dl, '0'
        dec rbx
        mov [rbx], dl
        test rax, rax
        jnz .loop
    
    mov rsi, rbx
    call print_string_64
    
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret

; راه‌اندازی IDT (Interrupt Descriptor Table)
setup_idt:
    ; ساده: فقط keyboard و timer
    ; در عمل کاملتر میشه
    ret

; راه‌اندازی تایمر (PIT - Programmable Interval Timer)
setup_timer:
    mov al, 0x36
    out 0x43, al
    mov ax, 11932       ; فرکانس ~100Hz
    out 0x40, al
    shr ax, 8
    out 0x40, al
    ret

; ========== هسته اصلی Sintax ==========
kernel_main_64:
    mov rsi, welcome_msg
    call print_string_64
    
    mov rsi, help_msg
    call print_string_64
    
    .command_loop:
        ; نمایش پرامپت
        mov rsi, prompt
        call print_string_64
        
        ; دریافت ورودی
        call get_input_64
        
        ; پردازش دستور
        mov rsi, input_buffer
        call process_command
        
        jmp .command_loop

; دریافت ورودی از صفحه کلید (اسکن کد ساده)
get_input_64:
    mov rdi, input_buffer
    mov rcx, 0
    
    .loop:
        xor ax, ax
        in al, 0x60        ; خواندن اسکن کد
        test al, 0x80      ; کلید رها شد؟
        jnz .loop
        
        ; تبدیل اسکن کد ساده به ASCII
        cmp al, 0x1C       ; Enter؟
        je .done
        cmp al, 0x0E       ; Backspace؟
        je .backspace
        
        mov bl, [scancode_to_ascii + rax]
        test bl, bl
        jz .loop
        
        ; نمایش و ذخیره
        mov [0xB8000 + rcx*2], bl
        mov byte [0xB8000 + rcx*2 + 1], 0x07
        mov [rdi + rcx], bl
        inc rcx
        jmp .loop
        
    .backspace:
        cmp rcx, 0
        je .loop
        dec rcx
        mov byte [0xB8000 + rcx*2], ' '
        jmp .loop
        
    .done:
        mov byte [rdi + rcx], 0
        call print_newline
        ret

process_command:
    ; help
    mov rdi, cmd_help
    call strcmp_64
    jc .help
    
    ; info
    mov rdi, cmd_info
    call strcmp_64
    jc .info
    
    ; clear
    mov rdi, cmd_clear
    call strcmp_64
    jc .clear
    
    ; optimize (نشان دادن بهینه‌سازی‌ها)
    mov rdi, cmd_optimize
    call strcmp_64
    jc .optimize
    
    ; version
    mov rdi, cmd_version
    call strcmp_64
    jc .version
    
    ; shutdown
    mov rdi, cmd_shutdown
    call strcmp_64
    jc .shutdown
    
    ; دستور ناشناخته
    mov rsi, unknown_msg
    call print_string_64
    ret
    
    .help:
        mov rsi, help_details
        call print_string_64
        ret
        
    .info:
        mov rsi, info_details
        call print_string_64
        ret
        
    .clear:
        call clear_screen_64
        mov rsi, sintax_header
        call print_string_64
        ret
        
    .optimize:
        mov rsi, optimize_msg
        call print_string_64
        ret
        
    .version:
        mov rsi, version_msg
        call print_string_64
        ret
        
    .shutdown:
        mov rsi, shutdown_msg
        call print_string_64
        ; خاموش کردن سیستم
        mov ax, 0x1000
        mov ax, ss
        mov sp, 0xf000
        mov ax, 0x5307
        mov bx, 0x0001
        mov cx, 0x0003
        int 0x15
        cli
        hlt
        ret

; مقایسه رشته‌ها (بهینه شده برای 64-bit)
strcmp_64:
    push rsi
    push rdi
    .loop:
        mov al, [rsi]
        mov bl, [rdi]
        cmp al, bl
        jne .not_equal
        cmp al, 0
        je .equal
        inc rsi
        inc rdi
        jmp .loop
    .not_equal:
        clc
        pop rdi
        pop rsi
        ret
    .equal:
        stc
        pop rdi
        pop rsi
        ret

print_newline:
    inc byte [cursor_y]
    mov byte [cursor_x], 0
    ret

; ========== دیتا سگمنت ==========
cursor_x:      db 0
cursor_y:      db 0
screen_offset: dq 0

sintax_header:
    db 0x0a
    db '========================================================', 0x0a
    db '     SINTAX OS v2.0 - 64-bit Optimized Kernel', 0x0a
    db '     High Performance | Long Mode | Paging Enabled', 0x0a
    db '========================================================', 0x0a, 0

welcome_msg:
    db 'System ready.', 0x0a, 0

help_msg:
    db 'Type "help" for available commands.', 0x0a, 0

prompt:
    db 'sintax> ', 0

cmd_help:     db 'help', 0
cmd_info:     db 'info', 0
cmd_clear:    db 'clear', 0
cmd_optimize: db 'optimize', 0
cmd_version:  db 'version', 0
cmd_shutdown: db 'shutdown', 0

help_details:
    db 0x0a
    db 'SINTAX OS Commands:', 0x0a
    db '  help      - Show this help', 0x0a
    db '  info      - System information (64-bit details)', 0x0a
    db '  clear     - Clear screen', 0x0a
    db '  optimize  - Show optimization features', 0x0a
    db '  version   - Show version info', 0x0a
    db '  shutdown  - Power off system', 0x0a
    db 0x0a
    db 'Optimizations: SIMD, Paging, Long Mode, Fast I/O', 0x0a, 0

info_details:
    db 0x0a
    db 'System Information:', 0x0a
    db '  Architecture: x86_64 (Long Mode)', 0x0a
    db '  Page Size: 2MB (Huge Pages)', 0x0a
    db '  Addressing: 64-bit', 0x0a
    db '  Max Memory: Theoretical 256TB', 0x0a
    db '  Paging: 4-level PML4', 0x0a
    db '  Optimizations: rep stosq, SIMD ready', 0x0a, 0

optimize_msg:
    db 0x0a
    db 'Optimization Features:', 0x0a
    db '  1. 64-bit Long Mode enabled', 0x0a
    db '  2. Huge Pages (2MB) for TLB efficiency', 0x0a
    db '  3. rep stosq for fast memory operations', 0x0a
    db '  4. Direct VRAM access (no BIOS calls)', 0x0a
    db '  5. Optimized string routines', 0x0a
    db '  6. Minimal interrupt latency', 0x0a, 0

version_msg:
    db 0x0a
    db 'SINTAX OS v2.0.0', 0x0a
    db 'Build: 64-bit Optimized', 0x0a
    db 'Date: 2024', 0x0a, 0

shutdown_msg:
    db 0x0a
    db 'Shutting down SINTAX OS...', 0x0a, 0

unknown_msg:
    db 'Unknown command. Type "help".', 0x0a, 0

; جدول تبدیل اسکن کد به ASCII
scancode_to_ascii:
    times 0x10 db 0
    db 0, 0, '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=', 0, 0
    db 'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p', '[', ']', 0, 0
    db 'a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', ';', 0, 0, 0, 'z'
    db 'x', 'c', 'v', 'b', 'n', 'm', ',', '.', '/', 0, '*', 0, ' '

input_buffer:
    times 256 db 0
buffer_end:
    times 32 db 0