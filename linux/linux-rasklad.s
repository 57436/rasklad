# rasklad.s — переключение раскладки при бездействии клавиатуры (Linux/X11)
# Сборка:  gcc rasklad.s -o rasklad -lX11 -lXi

.intel_syntax noprefix

.equ IDLE_LIMIT,      12000      # 12 секунд тишины с последней клавиши
.equ CHECK_PERIOD,    250000     # период проверки, мкс
.equ EN_GROUP,        0          # английская
.equ RU_GROUP,        1          # русская
.equ XkbUseCoreKbd,   0x100
.equ CLOCK_MONOTONIC, 1

# XI2
.equ GenericEvent,       35      # тип generic-события в XEvent
.equ XIAllMasterDevices, 1
.equ XI_RawKeyPress,     13
.equ XI_RawKeyRelease,   14
# смещение поля evtype внутри XGenericEvent
.equ EVTYPE_OFF,         36

.section .rodata
no_x_msg: .ascii "Не найден X-дисплей (сессия Wayland?)\n"
no_x_len = . - no_x_msg
xi_fail:  .ascii "XI2 недоступен на этом дисплее\n"
xi_len =  . - xi_fail
sw_msg:   .ascii "-> переключаю на RU\n"
sw_len =  . - sw_msg
dbg_g:    .ascii "g="
dbg_i:    .ascii " idle="

.section .data
maj:        .long 2          # желаемая версия XI2
min:        .long 2
mask_bytes: .byte 0, 0x60, 0 # биты XI_RawKeyPress(13) и XI_RawKeyRelease(14)
mask_struct:                 # XIEventMask { deviceid, mask_len, mask* }
            .long XIAllMasterDevices
            .long 3
            .quad mask_bytes

.section .bss
.align 8
dpy:           .space 8      # Display*
last_key:      .space 8      # тик последнего нажатия клавиши
english_since: .space 8      # 0 — английская не активна
last_debug:    .space 8
key_idle:      .space 8
state_buf:     .space 32     # XkbStateRec
evbuf:         .space 192    # XEvent
numbuf:        .space 24

.section .text
.globl main
main:
        push    rbx

        # ошибки X-сервера игнорируем, чтобы программа не падала
        lea     rdi, [rip+err_handler]
        call    XSetErrorHandler

        xor     edi, edi
        call    XOpenDisplay
        test    rax, rax
        je      .no_x
        mov     [rip+dpy], rax

        # проверяем XI2
        mov     rdi, [rip+dpy]
        lea     rsi, [rip+maj]
        lea     rdx, [rip+min]
        call    XIQueryVersion
        test    rax, rax
        jne     .no_xi

        # подписываемся на raw-события клавиатуры (приходят независимо от фокуса)
        mov     rdi, [rip+dpy]
        call    XDefaultRootWindow
        mov     rsi, rax
        mov     rdi, [rip+dpy]
        lea     rdx, [rip+mask_struct]
        mov     ecx, 1
        call    XISelectEvents

        call    now_ms
        mov     [rip+last_key], rax
        mov     QWORD PTR [rip+last_debug], 0
        mov     QWORD PTR [rip+english_since], 0

.main_loop:
        mov     edi, CHECK_PERIOD
        call    usleep

        # выкачиваем накопившиеся raw-события
        mov     rdi, [rip+dpy]
        call    XPending
        test    rax, rax
        je      .timer
.pump:
        mov     rdi, [rip+dpy]
        lea     rsi, [rip+evbuf]
        call    XNextEvent
        cmp     DWORD PTR [rip+evbuf], GenericEvent
        jne     .more
        mov     eax, DWORD PTR [rip+evbuf+36]      # evtype
        cmp     eax, XI_RawKeyPress
        je      .key
        cmp     eax, XI_RawKeyRelease
        jne     .more
.key:
        call    now_ms
        mov     [rip+last_key], rax
.more:
        mov     rdi, [rip+dpy]
        call    XPending
        test    rax, rax
        jne     .pump

.timer:
        mov     rdi, [rip+dpy]
        mov     esi, XkbUseCoreKbd
        lea     rdx, [rip+state_buf]
        call    XkbGetState
        movzx   eax, BYTE PTR [rip+state_buf]      # поле group — первое в структуре
        cmp     eax, EN_GROUP
        je      .english

        # не английская — бездействуем, отсчёт заново
        mov     QWORD PTR [rip+english_since], 0
        jmp     .dbg

.english:
        cmp     QWORD PTR [rip+english_since], 0
        jne     1f
        call    now_ms
        mov     [rip+english_since], rax
1:
        # условие 1: с последней клавиши прошло >= 12 секунд
        call    now_ms
        sub     rax, [rip+last_key]
        cmp     rax, IDLE_LIMIT
        jb      .dbg

        # условие 2: английская раскладка стоит уже >= 12 секунд
        call    now_ms
        sub     rax, [rip+english_since]
        cmp     rax, IDLE_LIMIT
        jb      .dbg

        # оба условия выполнены — переключаем на русскую
        mov     rdi, [rip+dpy]
        mov     esi, XkbUseCoreKbd
        mov     edx, RU_GROUP
        call    XkbLockGroup
        mov     QWORD PTR [rip+english_since], 0
        mov     eax, 1
        mov     edi, 2
        lea     rsi, [rip+sw_msg]
        mov     edx, sw_len
        syscall

.dbg:   # раз в секунду: текущая группа и время с последней клавиши
        call    now_ms
        mov     rcx, rax
        sub     rcx, [rip+last_debug]
        cmp     rcx, 1000
        jb      .main_loop
        mov     [rip+last_debug], rax
        sub     rax, [rip+last_key]
        mov     [rip+key_idle], rax

        mov     eax, 1
        mov     edi, 2
        lea     rsi, [rip+dbg_g]
        mov     edx, 2
        syscall
        movzx   edi, BYTE PTR [rip+state_buf]
        call    print_u64
        mov     eax, 1
        mov     edi, 2
        lea     rsi, [rip+dbg_i]
        mov     edx, 6
        syscall
        mov     rdi, [rip+key_idle]
        call    print_u64
        jmp     .main_loop

.no_xi:
        mov     eax, 1
        mov     edi, 2
        lea     rsi, [rip+xi_fail]
        mov     edx, xi_len
        syscall
        pop     rbx
        xor     eax, eax
        ret

.no_x:
        mov     eax, 1
        mov     edi, 2
        lea     rsi, [rip+no_x_msg]
        mov     edx, no_x_len
        syscall
        pop     rbx
        xor     eax, eax
        ret

# заглушка обработчика ошибок X: молча глотаем всё
err_handler:
        xor     eax, eax
        ret

# rdi = число: печать в stderr с переводом строки
print_u64:
        lea     rsi, [rip+numbuf+21]
        mov     BYTE PTR [rsi], 10
        mov     r8d, 1
        mov     rax, rdi
.dig:
        xor     edx, edx
        mov     ecx, 10
        div     rcx
        add     edx, 48
        dec     rsi
        mov     [rsi], dl
        inc     r8d
        test    rax, rax
        jnz     .dig
        mov     eax, 1
        mov     edi, 2
        mov     edx, r8d
        syscall
        ret

# rax = монотонное время в мс (timespec на стеке)
now_ms:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 16
        mov     edi, CLOCK_MONOTONIC
        mov     rsi, rsp
        call    clock_gettime
        mov     eax, DWORD PTR [rsp+8]
        mov     ecx, 1000000
        xor     edx, edx
        div     ecx
        mov     r8d, eax
        mov     rax, [rsp]
        imul    rax, rax, 1000
        add     rax, r8
        mov     rsp, rbp
        pop     rbp
        ret
