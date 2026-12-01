; main.asm - Programa de captura para Smart Tax System (Linux x86-64, sin libc)
;
;   ./captura < declaraciones.csv > normalizado.csv 2> errores.txt
;   ./captura --resumen < declaraciones.csv
;
; 1. Lee la entrada estandar completa en una region reservada con mmap.
; 2. Cuenta las lineas y reserva las columnas (SoA) con un solo mmap.
; 3. Llama a capturar() (captura.asm): valida y guarda cada registro.
; 4. Escribe los registros normalizados (montos en centavos) o el resumen,
;    y los errores con su numero de linea en la salida de errores.

default rel
extern capturar, sumar_columna

%define SYS_READ    0
%define SYS_WRITE   1
%define SYS_MMAP    9
%define SYS_EXIT    60
%define RESERVA     (1 << 32)           ; maximo de entrada: 4 GiB
%define MAX_ERRORES 1000
%define BYTES_REG   30                  ; 4 + 2 + 3 * 8 bytes por registro

section .bss
tabla:          resq 7                  ; n, cap, id, periodo, ingresos, deducciones, retenciones
errores:        resq MAX_ERRORES        ; { uint32 linea; uint32 codigo; }
total_errores:  resq 1
entrada:        resq 1                  ; inicio del texto
largo:          resq 1                  ; bytes leidos
salida:         resb 65536 + 128
sumas:          resq 3

section .rodata
op_resumen:     db "--resumen", 0
msg_1:          db "falta un numero o hay un caracter no valido", 0
msg_2:          db "el numero es demasiado grande", 0
msg_3:          db "el monto tiene mas de 2 decimales", 0
msg_4:          db "periodo no valido (AAAAMM, 2000-2099, mes 01-12)", 0
msg_5:          db "se esperaban 5 campos", 0
mensajes:       dq msg_1, msg_2, msg_3, msg_4, msg_5
t_linea:        db "linea ", 0
t_dos:          db ": ", 0
t_mas:          db "... y ", 0
t_mas2:         db " errores mas", 10, 0
t_grande:       db "error: la entrada supera 4 GiB", 10, 0
t_sinmem:       db "error: no hay memoria para las columnas", 10, 0
t_desb:         db "error: una suma no cabe en 64 bits", 10, 0

r_titulo:       db "Smart Tax System - captura de datos numericos", 10
                db "--------------------------------------------------", 10, 0
r_bytes:        db "Bytes de entrada", 0
r_validos:      db "Registros validos", 0
r_rechazados:   db "Registros rechazados", 0
r_memoria:      db "Memoria en columnas (bytes)", 0
r_porreg:       db "Bytes por registro: texto / columnas", 0
r_ing:          db "Total ingresos", 0
r_ded:          db "Total deducciones", 0
r_ret:          db "Total retenciones", 0
r_base:         db "Base gravable (ingresos - deducciones)", 0
r_barra:        db " / ", 0

section .text
global _start

; ---- salida con bufer ------------------------------------------------------
; r15 = posicion en 'salida'; r14 = descriptor (1 o 2)
vaciar:
        lea     rsi, [salida]
        mov     rdx, r15
        sub     rdx, rsi
        jz      .nada
        mov     eax, SYS_WRITE
        mov     rdi, r14
        syscall
.nada:  lea     r15, [salida]
        ret

; asegura espacio para 128 bytes mas
espacio:
        lea     rax, [salida + 65536]
        cmp     r15, rax
        jb      .ok
        call    vaciar
.ok:    ret

; pon_txt(rsi = cadena NUL)
pon_txt:
        call    espacio
.c:     mov     al, [rsi]
        test    al, al
        jz      .f
        mov     [r15], al
        inc     r15
        inc     rsi
        jmp     .c
.f:     ret

pon_car:                                ; al = caracter
        mov     [r15], al
        inc     r15
        ret

; pon_u64(rax): decimal sin separadores
pon_u64:
        push    rax
        call    espacio
        pop     rax
        mov     rdi, rax
        lea     r8, [rsp - 8]           ; digitos en la zona roja, de derecha a izquierda
        mov     rax, rdi
        mov     ecx, 10
.d:     xor     edx, edx
        div     rcx
        add     dl, '0'
        dec     r8
        mov     [r8], dl
        test    rax, rax
        jnz     .d
.copia: mov     dl, [r8]
        mov     [r15], dl
        inc     r15
        inc     r8
        lea     rax, [rsp - 8]
        cmp     r8, rax
        jb      .copia
        ret

; pon_miles(rax): decimal con comas cada 3 digitos
pon_miles:
        push    rax
        call    espacio
        pop     rax
        lea     r8, [rsp - 8]
        mov     ecx, 10
        xor     r9d, r9d                ; digitos escritos
.d:     cmp     r9d, 3
        jne     .sin_coma
        dec     r8
        mov     byte [r8], ','
        xor     r9d, r9d
.sin_coma:
        xor     edx, edx
        div     rcx
        add     dl, '0'
        dec     r8
        mov     [r8], dl
        inc     r9d
        test    rax, rax
        jnz     .d
.copia: mov     dl, [r8]
        mov     [r15], dl
        inc     r15
        inc     r8
        lea     rax, [rsp - 8]
        cmp     r8, rax
        jb      .copia
        ret

; pon_monto(rax = centavos con signo): "$-1,234.56"
pon_monto:
        mov     byte [r15], '$'
        inc     r15
        test    rax, rax
        jns     .pos
        mov     byte [r15], '-'
        inc     r15
        neg     rax                     ; INT64_MIN no llega aqui: las sumas se revisan
.pos:   xor     edx, edx
        mov     ecx, 100
        div     rcx                     ; rax = pesos, rdx = centavos
        push    rdx
        call    pon_miles
        mov     byte [r15], '.'
        inc     r15
        pop     rax
        mov     cl, 10
        div     cl                      ; al = decenas, ah = unidades
        add     ax, '00'
        mov     [r15], ax
        add     r15, 2
        ret

; columna: rellena con espacios hasta 40 caracteres desde r13 (inicio de linea)
columna:
        mov     rax, r15
        sub     rax, r13
        cmp     rax, 40
        jae     .f
        mov     byte [r15], ' '
        inc     r15
        jmp     columna
.f:     ret

; fila_resumen(rsi = etiqueta): escribe la etiqueta y alinea; el valor va despues
fila_resumen:
        mov     r13, r15
        call    pon_txt
        jmp     columna

; ---- programa principal ------------------------------------------------------
_start:                                 ; [rsp] = argc, [rsp + 16] = argv[1]

        ; 1. reservar 4 GiB virtuales (sin memoria fisica hasta que se usen) y leer
        mov     eax, SYS_MMAP
        xor     edi, edi
        mov     rsi, RESERVA
        mov     edx, 3                  ; PROT_READ | PROT_WRITE
        mov     r10d, 0x4022            ; MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE
        mov     r8, -1
        xor     r9d, r9d
        syscall
        test    rax, rax
        js      .sin_memoria
        mov     [entrada], rax
        mov     r12, rax                ; posicion de escritura
.leer:
        mov     rdx, RESERVA            ; ADD no acepta inmediatos de 64 bits
        add     rdx, [entrada]
        sub     rdx, r12                ; espacio restante
        jz      .muy_grande
        cmp     rdx, 1 << 20
        jbe     .pedir
        mov     edx, 1 << 20
.pedir: mov     eax, SYS_READ
        xor     edi, edi
        mov     rsi, r12
        syscall
        test    rax, rax
        jle     .leido                  ; 0 = fin de archivo
        add     r12, rax
        jmp     .leer
.leido:
        sub     r12, [entrada]
        mov     [largo], r12

        ; 2. contar lineas -> capacidad de las columnas
        mov     rsi, [entrada]
        mov     rcx, r12
        mov     ebx, 1                  ; una linea mas por si la ultima no tiene '\n'
.contar:
        test    rcx, rcx
        jz      .contado
        cmp     byte [rsi], 10
        jne     .sig
        inc     rbx
.sig:   inc     rsi
        dec     rcx
        jmp     .contar
.contado:
        mov     [tabla + 8], rbx        ; capacidad
        imul    rsi, rbx, BYTES_REG
        add     rsi, 64                 ; margen para alinear
        mov     eax, SYS_MMAP
        xor     edi, edi
        mov     edx, 3
        mov     r10d, 0x22              ; MAP_PRIVATE | MAP_ANONYMOUS
        mov     r8, -1
        xor     r9d, r9d
        syscall
        test    rax, rax
        js      .sin_memoria
        ; columnas de 8 bytes primero (alineadas a 8), despues las de 4 y 2
        mov     [tabla + 32], rax       ; ingresos
        lea     rax, [rax + rbx * 8]
        mov     [tabla + 40], rax       ; deducciones
        lea     rax, [rax + rbx * 8]
        mov     [tabla + 48], rax       ; retenciones
        lea     rax, [rax + rbx * 8]
        mov     [tabla + 16], rax       ; id
        lea     rax, [rax + rbx * 4]
        mov     [tabla + 24], rax       ; periodo

        ; 3. capturar
        mov     rdi, [entrada]
        mov     rsi, [largo]
        lea     rdx, [tabla]
        lea     rcx, [errores]
        mov     r8d, MAX_ERRORES
        lea     r9, [total_errores]
        call    capturar

        ; 4a. errores en la salida de errores
        lea     r15, [salida]
        mov     r14d, 2
        mov     r12, [total_errores]
        cmp     r12, MAX_ERRORES
        jbe     .n_err
        mov     r12d, MAX_ERRORES
.n_err: xor     ebx, ebx
.err:   cmp     rbx, r12
        jae     .err_fin
        lea     rsi, [t_linea]
        call    pon_txt
        lea     rcx, [errores]
        mov     eax, [rcx + rbx * 8]
        call    pon_u64
        lea     rsi, [t_dos]
        call    pon_txt
        lea     rcx, [errores]
        mov     eax, [rcx + rbx * 8 + 4]
        dec     eax
        lea     rcx, [mensajes]
        mov     rsi, [rcx + rax * 8]
        call    pon_txt
        mov     al, 10
        call    pon_car
        inc     rbx
        jmp     .err
.err_fin:
        mov     rax, [total_errores]
        cmp     rax, MAX_ERRORES
        jbe     .err_listo
        lea     rsi, [t_mas]
        call    pon_txt
        mov     rax, [total_errores]
        sub     rax, MAX_ERRORES
        call    pon_u64
        lea     rsi, [t_mas2]
        call    pon_txt
.err_listo:
        call    vaciar

        ; 4b. salida estandar: resumen o registros normalizados
        mov     r14d, 1
        mov     rbx, [rsp]              ; argc (_start no apila nada: rsp sigue igual)
        cmp     rbx, 2
        jb      .registros
        mov     rsi, [rsp + 16]         ; argv[1]
        lea     rdi, [op_resumen]
.cmp:   mov     al, [rsi]
        cmp     al, [rdi]
        jne     .registros
        test    al, al
        jz      .resumen
        inc     rsi
        inc     rdi
        jmp     .cmp

; ---- registros normalizados: id,AAAAMM,ingresos,deducciones,retenciones -----
.registros:
        xor     ebx, ebx
.fila:  cmp     rbx, [tabla]
        jae     .salir
        mov     rcx, [tabla + 16]
        mov     eax, [rcx + rbx * 4]
        call    pon_u64
        mov     al, ','
        call    pon_car
        mov     rcx, [tabla + 24]
        movzx   r12d, word [rcx + rbx * 2]
        mov     eax, r12d
        shr     eax, 4
        add     eax, 2000               ; anio
        call    pon_u64
        mov     eax, r12d
        and     eax, 15                 ; mes en 2 digitos
        mov     cl, 10
        div     cl
        add     ax, '00'
        mov     [r15], ax
        add     r15, 2
%macro CENTAVOS 1
        mov     al, ','
        call    pon_car
        mov     rcx, [tabla + %1]
        mov     rax, [rcx + rbx * 8]
        call    pon_u64
%endmacro
        CENTAVOS 32
        CENTAVOS 40
        CENTAVOS 48
        mov     al, 10
        call    pon_car
        inc     rbx
        jmp     .fila

; ---- resumen -----------------------------------------------------------------
.resumen:
        lea     rsi, [r_titulo]
        call    pon_txt
        lea     rsi, [r_bytes]
        call    fila_resumen
        mov     rax, [largo]
        call    pon_miles
        mov     al, 10
        call    pon_car
        lea     rsi, [r_validos]
        call    fila_resumen
        mov     rax, [tabla]
        call    pon_miles
        mov     al, 10
        call    pon_car
        lea     rsi, [r_rechazados]
        call    fila_resumen
        mov     rax, [total_errores]
        call    pon_miles
        mov     al, 10
        call    pon_car
        lea     rsi, [r_memoria]
        call    fila_resumen
        imul    rax, [tabla], BYTES_REG
        call    pon_miles
        mov     al, 10
        call    pon_car
        lea     rsi, [r_porreg]
        call    fila_resumen
        mov     rcx, [tabla]
        add     rcx, [total_errores]    ; lineas con datos
        xor     eax, eax
        test    rcx, rcx
        jz      .sin_lineas
        mov     rax, [largo]
        xor     edx, edx
        div     rcx                     ; bytes de texto por linea
.sin_lineas:
        call    pon_u64
        lea     rsi, [r_barra]
        call    pon_txt
        mov     eax, BYTES_REG
        call    pon_u64
        mov     al, 10
        call    pon_car

        ; sumas con deteccion de desbordamiento
%macro SUMA 2                            ; %1 = desplazamiento de la columna, %2 = indice
        mov     rdi, [tabla + %1]
        mov     rsi, [tabla]
        lea     rdx, [sumas + %2 * 8]
        call    sumar_columna
        test    eax, eax
        jnz     .desbordamiento
%endmacro
        SUMA    32, 0
        SUMA    40, 1
        SUMA    48, 2
        lea     rsi, [r_ing]
        call    fila_resumen
        mov     rax, [sumas]
        call    pon_monto
        mov     al, 10
        call    pon_car
        lea     rsi, [r_ded]
        call    fila_resumen
        mov     rax, [sumas + 8]
        call    pon_monto
        mov     al, 10
        call    pon_car
        lea     rsi, [r_ret]
        call    fila_resumen
        mov     rax, [sumas + 16]
        call    pon_monto
        mov     al, 10
        call    pon_car
        lea     rsi, [r_base]
        call    fila_resumen
        mov     rax, [sumas]
        sub     rax, [sumas + 8]
        jo      .desbordamiento
        call    pon_monto
        mov     al, 10
        call    pon_car

.salir:
        call    vaciar
        mov     eax, SYS_EXIT
        xor     edi, edi
        syscall

.desbordamiento:
        lea     rsi, [t_desb]
        jmp     .fatal
.muy_grande:
        lea     rsi, [t_grande]
        jmp     .fatal
.sin_memoria:
        lea     rsi, [t_sinmem]
.fatal:
        mov     r14d, 2
        lea     r15, [salida]
        call    pon_txt
        call    vaciar
        mov     eax, SYS_EXIT
        mov     edi, 1
        syscall

section .note.GNU-stack noalloc noexec nowrite progbits
