format PE GUI 4.0
entry start
stack 10000h

include 'C:\fasm\INCLUDE\win32a.inc'

IDLE_LIMIT   equ 30000       ; 30 секунд тишины
CHECK_PERIOD equ 250         ; период проверки, мс

LANG_ENGLISH equ 0x009       ; код английского €зыка (люба€ en-* раскладка)
WM_INPUTLANGCHANGEREQUEST equ 0x50

ID_BTN_START equ 1001
ID_BTN_STOP  equ 1002

section '.idata' import data readable writeable
  library kernel32,'KERNEL32.DLL',\
          user32,'USER32.DLL'
  import kernel32,\
         GetModuleHandle,'GetModuleHandleA',\
         GetTickCount,'GetTickCount',\
         ExitProcess,'ExitProcess'
  import user32,\
         RegisterClassExA,'RegisterClassExA',\
         CreateWindowExA,'CreateWindowExA',\
         LoadCursorA,'LoadCursorA',\
         DefWindowProcA,'DefWindowProcA',\
         DestroyWindow,'DestroyWindow',\
         PostQuitMessage,'PostQuitMessage',\
         GetMessageA,'GetMessageA',\
         TranslateMessage,'TranslateMessage',\
         DispatchMessageA,'DispatchMessageA',\
         SetTimer,'SetTimer',\
         KillTimer,'KillTimer',\
         SetWindowsHookExA,'SetWindowsHookExA',\
         UnhookWindowsHookEx,'UnhookWindowsHookEx',\
         CallNextHookEx,'CallNextHookEx',\
         GetForegroundWindow,'GetForegroundWindow',\
         GetWindowThreadProcessId,'GetWindowThreadProcessId',\
         GetKeyboardLayout,'GetKeyboardLayout',\
         PostMessageA,'PostMessageA'

section '.data' data readable writeable
  clsname   db 'RaskladClass',0
  appname   db '–аскладка',0
  btn_class db 'BUTTON',0
  btn_start db '—тарт логики',0
  btn_stop  db '—топ логики',0

  rus_hkl       dd 0x04190419   ; HKL русской раскладки
  hInst         dd 0
  hhk           dd 0            ; 0 Ч хук не установлен
  main_hwnd     dd 0
  last_input    dd 0            ; тик последнего нажати€ клавиши
  english_since dd 0            ; когда раскладка стала английской (0 Ч не английска€)
  msg           MSG
  wc            WNDCLASSEX

section '.code' code readable executable
start:
        invoke  GetModuleHandle, 0
        mov     [hInst], eax

        ; регистрируем класс окна
        mov     [wc.cbSize], sizeof.WNDCLASSEX
        mov     [wc.style], 0
        mov     [wc.lpfnWndProc], WindowProc
        mov     [wc.cbClsExtra], 0
        mov     [wc.cbWndExtra], 0
        mov     [wc.hInstance], eax
        mov     [wc.hIcon], 0
        invoke  LoadCursorA, 0, IDC_ARROW
        mov     [wc.hCursor], eax
        mov     [wc.hbrBackground], COLOR_BTNFACE+1
        mov     [wc.lpszMenuName], 0
        mov     [wc.lpszClassName], clsname
        mov     [wc.hIconSm], 0
        invoke  RegisterClassExA, wc
        test    eax, eax
        jz      quit

        invoke  GetTickCount
        mov     [last_input], eax

        ; создаЄм окно; WS_OVERLAPPEDWINDOW даЄт черту, крестик и рамку
        invoke  CreateWindowExA, 0, clsname, appname, WS_OVERLAPPEDWINDOW+WS_VISIBLE,\
                100, 100, 310, 150, 0, 0, [hInst], 0
        mov     [main_hwnd], eax
        test    eax, eax
        jz      quit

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
; ќконна€ процедура
; -----------------------------------------------------------
proc WindowProc hwn, wmsg, wparam, lparam
        cmp     [wmsg], WM_CREATE
        je      .wmcreate
        cmp     [wmsg], WM_COMMAND
        je      .wmcommand
        cmp     [wmsg], WM_CLOSE
        je      .wmclose
        cmp     [wmsg], WM_DESTROY
        je      .wmdestroy
.def:
        invoke  DefWindowProcA, [hwn], [wmsg], [wparam], [lparam]
        jmp     .finish

.wmcreate:
        invoke  CreateWindowExA, 0, btn_class, btn_start, WS_CHILD+WS_VISIBLE,\
                30, 40, 110, 30, [hwn], ID_BTN_START, [hInst], 0
        invoke  CreateWindowExA, 0, btn_class, btn_stop, WS_CHILD+WS_VISIBLE,\
                160, 40, 110, 30, [hwn], ID_BTN_STOP, [hInst], 0
        xor     eax, eax
        jmp     .finish

.wmcommand:
        cmp     [wparam], ID_BTN_START
        je      .start
        cmp     [wparam], ID_BTN_STOP
        je      .stop
        xor     eax, eax
        jmp     .finish

.start:                         ; включить логику
        cmp     [hhk], 0        ; защита от повторного старта
        jne     .ret0
        invoke  GetTickCount
        mov     [last_input], eax
        mov     [english_since], 0
        invoke  SetWindowsHookExA, WH_KEYBOARD_LL, KeyHook, [hInst], 0
        mov     [hhk], eax
        invoke  SetTimer, [main_hwnd], 1, CHECK_PERIOD, TimerProc
.ret0:
        xor     eax, eax
        jmp     .finish

.stop:                          ; выключить логику
        cmp     [hhk], 0
        je      .ret0
        invoke  KillTimer, [main_hwnd], 1
        invoke  UnhookWindowsHookEx, [hhk]
        mov     [hhk], 0
        mov     [english_since], 0
        xor     eax, eax
        jmp     .finish

.wmclose:
        invoke  DestroyWindow, [hwn]
        xor     eax, eax
        jmp     .finish

.wmdestroy:                     ; крестик Ч глушим всЄ и выходим
        cmp     [hhk], 0
        je      .nohook
        invoke  KillTimer, [main_hwnd], 1
        invoke  UnhookWindowsHookEx, [hhk]
        mov     [hhk], 0
.nohook:
        invoke  PostQuitMessage, 0
        xor     eax, eax
        jmp     .finish

.finish:
        ret
endp

; -----------------------------------------------------------
; ’ук: запоминаем врем€ каждого нажати€ клавиши
; -----------------------------------------------------------
proc KeyHook uses ebx, ncode, wParam, lParam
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
; “аймер: провер€ем раскладку и тишину
; -----------------------------------------------------------
proc TimerProc uses ebx, hwnd_, msg_, id_, time_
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

        ; английска€ раскладка активна
        cmp     [english_since], 0
        jne     @f
        mov     [english_since], ebx       ; стартова€ точка Ч момент включени€ английской
@@:
        ; условие 1: с последнего нажати€ прошло >= 30 секунд
        mov     eax, ebx
        sub     eax, [last_input]
        cmp     eax, IDLE_LIMIT
        jb      .ret

        ; условие 2: английска€ раскладка стоит уже >= 30 секунд
        mov     eax, ebx
        sub     eax, [english_since]
        cmp     eax, IDLE_LIMIT
        jb      .ret

        ; оба услови€ выполнены Ч переключаем на русскую
        invoke  GetForegroundWindow        ; окно могли сменить Ч берЄм заново
        invoke  PostMessageA, eax, WM_INPUTLANGCHANGEREQUEST, 0, [rus_hkl]
        mov     [english_since], 0
        jmp     .ret

.not_english:
        mov     [english_since], 0         ; раскладка не английска€ Ч отсчЄт заново
.ret:
        ret
endp
section '.rsrc' resource data readable

  directory RT_ICON,icons,\
            RT_GROUP_ICON,group_icons

  resource icons,\
           1,LANG_NEUTRAL,icon_data

  resource group_icons,\
           1,LANG_NEUTRAL,main_icon

  icon main_icon,icon_data,'rasklad.ico'
