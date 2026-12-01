; captura.asm - Captura y almacenamiento de datos numericos para Smart Tax System
; NASM, x86-64, System V AMD64 ABI. Sin libc; se puede enlazar en un programa
; estatico (src/main.asm) o en una biblioteca compartida (pruebas con ctypes).
;
;   int    parsear_entero(const char **p, const char *fin, uint64_t max, uint64_t *out)
;   int    parsear_monto(const char **p, const char *fin, int64_t *centavos)
;   size_t capturar(const char *buf, size_t n, Tabla *t,
;                   Error *errores, size_t max_errores, size_t *total_errores)
;   int    sumar_columna(const int64_t *v, size_t n, int64_t *suma)   1 = desbordamiento
;
; Codigos de error (tambien los devuelven los parsers):
;   1 = falta un numero o hay un caracter no valido
;   2 = el numero no cabe (desbordamiento de 64 bits o mayor que el maximo)
;   3 = mas de 2 decimales
;   4 = periodo no valido (AAAAMM con anio 2000-2099 y mes 01-12)
;   5 = numero de campos distinto de 5
;
; Tabla (estructura de columnas, SoA). Cada columna es un arreglo contiguo:
;   +0  n            registros validos guardados
;   +8  capacidad    registros que caben en cada columna
;   +16 id           uint32_t *   contribuyente
;   +24 periodo      uint16_t *   (anio - 2000) << 4 | mes
;   +32 ingresos     int64_t  *   centavos
;   +40 deducciones  int64_t  *   centavos
;   +48 retenciones  int64_t  *   centavos
; Error: { uint32_t linea; uint32_t codigo; }  (8 bytes)

default rel
section .text

global parsear_entero, parsear_monto, capturar, sumar_columna

%define T_N      0
%define T_CAP    8
%define T_ID     16
%define T_PER    24
%define T_ING    32
%define T_DED    40
%define T_RET    48

; ---------------------------------------------------------------------------
; termina_campo: CF = 0 si r8 esta al final del buffer o en ',', '\n', '\r'
; (r8 = cursor, rsi = fin). Usa cl.
%macro VERIFICAR_FIN 1                   ; %1 = etiqueta de error
        cmp     r8, rsi
        jae     %%ok
        mov     cl, [r8]
        cmp     cl, ','
        je      %%ok
        cmp     cl, 10
        je      %%ok
        cmp     cl, 13
        je      %%ok
        jmp     %1
%%ok:
%endmacro

; ---------------------------------------------------------------------------
; parsear_entero(rdi=&p, rsi=fin, rdx=max, rcx=out) -> eax = codigo
; Entero sin signo en decimal. Cada digito: valor = valor * 10 + d.
; MUL deja CF = 1 si el producto no cabe en 64 bits; ADD deja CF = 1 si la suma
; no cabe. Cualquiera de los dos es desbordamiento.
parsear_entero:
        mov     r8, [rdi]               ; cursor
        mov     r9, rdx                 ; maximo
        mov     r10, rcx                ; destino
        xor     eax, eax                ; valor
        xor     r11d, r11d              ; digitos leidos
        mov     ecx, 10
.digito:
        cmp     r8, rsi
        jae     .fin
        movzx   edx, byte [r8]
        sub     edx, '0'
        cmp     edx, 9
        ja      .fin                    ; no es digito (sin signo: atrapa < '0' y > '9')
        push    rdx
        mul     rcx                     ; rdx:rax = valor * 10
        pop     rdx
        jc      .desborde
        add     rax, rdx
        jc      .desborde
        inc     r8
        inc     r11
        jmp     .digito
.fin:
        test    r11, r11
        jz      .invalido
        VERIFICAR_FIN .invalido
        cmp     rax, r9
        ja      .desborde
        mov     [r10], rax
        mov     [rdi], r8
        xor     eax, eax
        ret
.invalido:
        mov     eax, 1
        ret
.desborde:
        mov     eax, 2
        ret

; ---------------------------------------------------------------------------
; parsear_monto(rdi=&p, rsi=fin, rdx=centavos) -> eax = codigo
; Monto no negativo con 0, 1 o 2 decimales: "1500", "1500.5", "1500.50".
; Se guarda como entero en centavos (sin punto flotante): 1500.5 -> 150050.
; IMUL con signo deja OF = 1 si el resultado no cabe en int64.
parsear_monto:
        mov     r8, [rdi]
        mov     r10, rdx
        xor     eax, eax                ; parte entera
        xor     r11d, r11d              ; digitos enteros
.entero:
        cmp     r8, rsi
        jae     .sin_decimales
        movzx   edx, byte [r8]
        sub     edx, '0'
        cmp     edx, 9
        ja      .punto
        imul    rax, rax, 10
        jo      .desborde
        add     rax, rdx
        jo      .desborde
        inc     r8
        inc     r11
        jmp     .entero
.punto:
        test    r11, r11
        jz      .invalido               ; ".50" o campo vacio
        cmp     byte [r8], '.'
        jne     .sin_decimales
        inc     r8
        imul    rax, rax, 100           ; pesos -> centavos
        jo      .desborde
        ; hasta 2 decimales
        xor     r9d, r9d                ; valor de los decimales
        xor     r11d, r11d              ; cuantos
.decimal:
        cmp     r8, rsi
        jae     .fin_decimales
        movzx   edx, byte [r8]
        sub     edx, '0'
        cmp     edx, 9
        ja      .fin_decimales
        cmp     r11d, 2
        je      .tres_decimales
        imul    r9d, r9d, 10
        add     r9d, edx
        inc     r8
        inc     r11d
        jmp     .decimal
.fin_decimales:
        test    r11d, r11d
        jz      .invalido               ; "15." sin decimales
        cmp     r11d, 1
        jne     .sumar
        imul    r9d, r9d, 10            ; "1500.5" -> 50 centavos
.sumar:
        add     rax, r9
        jo      .desborde
        jmp     .terminar
.sin_decimales:
        test    r11, r11
        jz      .invalido
        imul    rax, rax, 100
        jo      .desborde
.terminar:
        VERIFICAR_FIN .invalido
        mov     [r10], rax
        mov     [rdi], r8
        xor     eax, eax
        ret
.invalido:
        mov     eax, 1
        ret
.desborde:
        mov     eax, 2
        ret
.tres_decimales:
        mov     eax, 3
        ret

; ---------------------------------------------------------------------------
; capturar(rdi=buf, rsi=n, rdx=tabla, rcx=errores, r8=max_errores, r9=&total_errores)
; Recorre el texto linea por linea. Cada linea valida se guarda en la siguiente
; posicion de cada columna; cada linea con error se registra y se descarta.
; Devuelve en rax el numero de registros guardados.
;
; Marco de pila (rsp):
;   +0  cursor (char *)       +8  id         +16 periodo
;   +24 ingresos              +32 deducciones +40 retenciones
;   +48 max_errores           +56 &total_errores
capturar:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 72
        mov     [rsp], rdi              ; cursor
        lea     r13, [rdi + rsi]        ; fin del texto
        mov     r14, rdx                ; tabla
        mov     rbx, rcx                ; arreglo de errores
        mov     [rsp + 48], r8
        mov     [rsp + 56], r9
        xor     ebp, ebp                ; errores encontrados
        xor     r15d, r15d              ; numero de linea
        mov     qword [r14 + T_N], 0

.linea:
        mov     r12, [rsp]
        cmp     r12, r13
        jae     .terminado
        inc     r15
        mov     al, [r12]
        cmp     al, 10
        je      .saltar_linea           ; linea vacia
        cmp     al, 13
        je      .saltar_linea
        cmp     r15, 1
        jne     .campos
        sub     al, '0'
        cmp     al, 9
        ja      .saltar_linea           ; encabezado en la primera linea

.campos:
        ; 1. contribuyente: 1 a 4,294,967,295
        lea     rdi, [rsp]
        mov     rsi, r13
        mov     edx, 0xFFFFFFFF
        lea     rcx, [rsp + 8]
        call    parsear_entero
        test    eax, eax
        jnz     .error
        cmp     qword [rsp + 8], 0
        je      .error_invalido
        call    .coma
        jnz     .error
        ; 2. periodo AAAAMM
        lea     rdi, [rsp]
        mov     rsi, r13
        mov     edx, 999999
        lea     rcx, [rsp + 16]
        call    parsear_entero
        test    eax, eax
        jnz     .error_periodo_num
        mov     eax, [rsp + 16]
        xor     edx, edx
        mov     ecx, 100
        div     ecx                     ; eax = anio, edx = mes
        sub     eax, 2000
        cmp     eax, 99
        ja      .error_periodo          ; sin signo: atrapa anios < 2000
        dec     edx
        cmp     edx, 11
        ja      .error_periodo          ; mes 0 o > 12
        inc     edx
        shl     eax, 4
        or      eax, edx                ; (anio - 2000) << 4 | mes
        mov     [rsp + 16], rax
        call    .coma
        jnz     .error
        ; 3, 4 y 5. montos en centavos
        lea     rdi, [rsp]
        mov     rsi, r13
        lea     rdx, [rsp + 24]
        call    parsear_monto
        test    eax, eax
        jnz     .error
        call    .coma
        jnz     .error
        lea     rdi, [rsp]
        mov     rsi, r13
        lea     rdx, [rsp + 32]
        call    parsear_monto
        test    eax, eax
        jnz     .error
        call    .coma
        jnz     .error
        lea     rdi, [rsp]
        mov     rsi, r13
        lea     rdx, [rsp + 40]
        call    parsear_monto
        test    eax, eax
        jnz     .error
        ; despues del ultimo campo solo puede venir el fin de linea
        mov     r12, [rsp]
        cmp     r12, r13
        jae     .guardar
        cmp     byte [r12], ','
        je      .error_campos

.guardar:
        mov     rax, [r14 + T_N]
        cmp     rax, [r14 + T_CAP]
        jae     .saltar_linea           ; sin espacio (no ocurre si cap = lineas)
        mov     rcx, [r14 + T_ID]
        mov     edx, [rsp + 8]
        mov     [rcx + rax * 4], edx
        mov     rcx, [r14 + T_PER]
        mov     edx, [rsp + 16]
        mov     [rcx + rax * 2], dx
        mov     rcx, [r14 + T_ING]
        mov     rdx, [rsp + 24]
        mov     [rcx + rax * 8], rdx
        mov     rcx, [r14 + T_DED]
        mov     rdx, [rsp + 32]
        mov     [rcx + rax * 8], rdx
        mov     rcx, [r14 + T_RET]
        mov     rdx, [rsp + 40]
        mov     [rcx + rax * 8], rdx
        inc     qword [r14 + T_N]
        jmp     .saltar_linea

.error_periodo_num:
        cmp     eax, 2
        jne     .error                  ; codigo 1: no es numero
.error_periodo:
        mov     eax, 4
        jmp     .error
.error_invalido:
        mov     eax, 1
        jmp     .error
.error_campos:
        mov     eax, 5
.error:
        cmp     rbp, [rsp + 48]
        jae     .contar_error
        mov     [rbx + rbp * 8], r15d   ; linea
        mov     [rbx + rbp * 8 + 4], eax ; codigo
.contar_error:
        inc     rbp

.saltar_linea:                          ; avanza el cursor despues del siguiente '\n'
        mov     r12, [rsp]
.buscar:
        cmp     r12, r13
        jae     .fin_linea
        cmp     byte [r12], 10
        je      .salto
        inc     r12
        jmp     .buscar
.salto:
        inc     r12
.fin_linea:
        mov     [rsp], r12
        jmp     .linea

.terminado:
        mov     rcx, [rsp + 56]
        mov     [rcx], rbp
        mov     rax, [r14 + T_N]
        add     rsp, 72
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

; .coma: consume una ',' en el cursor. ZF = 1 si la encontro.
; Si no, eax = 5 (faltan campos) y ZF = 0. Se llama con 'call', asi que
; el marco de capturar queda en rsp + 8.
.coma:
        mov     rax, [rsp + 8]          ; cursor
        cmp     rax, r13
        jae     .falta
        cmp     byte [rax], ','
        jne     .falta
        inc     rax
        mov     [rsp + 8], rax
        xor     eax, eax                ; ZF = 1
        ret
.falta:
        mov     eax, 5
        test    eax, eax                ; ZF = 0
        ret

; ---------------------------------------------------------------------------
; sumar_columna(rdi=v, rsi=n, rdx=&suma) -> eax = 1 si la suma no cabe en int64
; JO detecta el desbordamiento con signo en cada ADD.
sumar_columna:
        xor     eax, eax
        xor     ecx, ecx                ; suma
.siguiente:
        test    rsi, rsi
        jz      .listo
        add     rcx, [rdi]
        jo      .desborde
        add     rdi, 8
        dec     rsi
        jmp     .siguiente
.desborde:
        mov     eax, 1
.listo:
        mov     [rdx], rcx
        ret

section .note.GNU-stack noalloc noexec nowrite progbits
