format PE GUI 4.0
entry start
stack 10000h

include 'C:\fasm\INCLUDE\win32a.inc'

IDLE_LIMIT   equ 10000       ; 10 секунд тишины — как в Linux-версии
CHECK_PERIOD equ 250         ; период проверки, мс

LANG_ENGLISH equ 0x009       ; код английского языка (любая en-* раскладка)
WM_INPUTLANGCHANGEREQUEST equ 0x50

section '.idata' import data readable writeable
  library kernel32,'KERNEL32.DLL',\
          user32,'USER32.DLL'
  import kernel32,\
         GetModuleHandle,'GetModuleHandleA',\
         GetTickCount,'GetTickCount',\
         ExitProcess,'ExitProcess'
  import user32,\
         SetWindowsHookExA,'SetWindowsHookExA',\
         UnhookWindowsHookEx,'UnhookWindowsHookEx',\
         CallNextHookEx,'CallNextHookEx',\
         GetForegroundWindow,'GetForegroundWindow',\
         GetWindowThreadProcessId,'GetWindowThreadProcessId',\
         GetKeyboardLayout,'GetKeyboardLayout',\
         PostMessageA,'PostMessageA',\
         SetTimer,'SetTimer',\
         KillTimer,'KillTimer',\
         GetMessageA,'GetMessageA',\
         TranslateMessage,'TranslateMessage',\
         DispatchMessageA,'DispatchMessageA'

section '.data' data readable writeable
  rus_hkl       dd 0x04190419   ; HKL русской раскладки
  hInst         dd 0
  hhk           dd 0            ; 0 — хук не установлен
  last_input    dd 0            ; тик последнего нажатия клавиши
  english_since dd 0            ; когда раскладка стала английской (0 — не английская)
  msg           MSG

section '.code' code readable executable
start:
        invoke  GetModuleHandle, 0
        mov     [hInst], eax

        invoke  GetTickCount
        mov     [last_input], eax

        ; ставим низкоуровневый хук клавиатуры
        invoke  SetWindowsHookExA, WH_KEYBOARD_LL, KeyHook, [hInst], 0
        test    eax, eax
        jz      quit
        mov     [hhk], eax

        ; таймер без окна: сообщения таймера приходят в этот же цикл
        invoke  SetTimer, 0, 1, CHECK_PERIOD, TimerProc

msg_loop:
        invoke  GetMessageA, msg, 0, 0, 0
        cmp     eax, 0
        je      quit
        invoke  TranslateMessage, msg
        invoke  DispatchMessageA, msg
        jmp     msg_loop

quit:
        invoke  ExitProcess, 0

; -----------------------------------------------------------
; Хук: запоминаем время каждого нажатия клавиши
; -----------------------------------------------------------
proc KeyHook ncode, wParam, lParam
        cmp     [ncode], 0
        jl      .pass
        cmp     [wParam], WM_KEYDOWN
        je      .key
        cmp     [wParam], WM_SYSKEYDOWN
        jne     .pass
.key:
        invoke  GetTickCount
        mov     [last_input], eax
.pass:
        invoke  CallNextHookEx, 0, [ncode], [wParam], [lParam]
        ret
endp

; -----------------------------------------------------------
; Таймер: проверяем раскладку и тишину
; -----------------------------------------------------------
proc TimerProc hwnd_, msg_, id_, time_
        invoke  GetTickCount
        mov     ebx, eax

        invoke  GetForegroundWindow
        test    eax, eax
        jz      .not_english
        invoke  GetWindowThreadProcessId, eax, 0
        invoke  GetKeyboardLayout, eax
        and     eax, 0x3FF
        cmp     eax, LANG_ENGLISH
        jne     .not_english

        ; английская раскладка активна
        cmp     [english_since], 0
        jne     @f
        mov     [english_since], ebx       ; стартовая точка — момент включения английской
@@:
        ; условие 1: с последнего нажатия прошло >= IDLE_LIMIT
        mov     eax, ebx
        sub     eax, [last_input]
        cmp     eax, IDLE_LIMIT
        jb      .ret

        ; условие 2: английская раскладка стоит уже >= IDLE_LIMIT
        mov     eax, ebx
        sub     eax, [english_since]
        cmp     eax, IDLE_LIMIT
        jb      .ret

        ; оба условия выполнены — переключаем на русскую
        invoke  GetForegroundWindow        ; окно могли сменить — берём заново
        invoke  PostMessageA, eax, WM_INPUTLANGCHANGEREQUEST, 0, [rus_hkl]
        mov     [english_since], 0
        jmp     .ret

.not_english:
        mov     [english_since], 0         ; раскладка не английская — отсчёт заново
.ret:
        ret
endp
