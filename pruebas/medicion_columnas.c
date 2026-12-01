/* medicion_columnas.c - Suma de la columna de ingresos con dos organizaciones de memoria:
 *   arreglo de estructuras (AoS): 32 bytes por registro, se leen todos
 *   columnas (SoA, como captura.asm): solo se leen los 8 bytes de ingresos
 * La suma en columnas usa sumar_columna() de captura.asm (ADD + JO). */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

int sumar_columna(const int64_t *v, size_t n, int64_t *suma);

typedef struct { uint32_t id; uint16_t periodo; int64_t ingresos, deducciones, retenciones; } Registro;

static double ahora(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
static int cmp(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }

/* misma deteccion de desbordamiento que sumar_columna, pero recorriendo estructuras */
__attribute__((noipa)) static int sumar_aos(const Registro *r, size_t n, int64_t *suma) {
    int64_t s = 0;
    for (size_t i = 0; i < n; i++)
        if (__builtin_add_overflow(s, r[i].ingresos, &s)) { *suma = s; return 1; }
    *suma = s;
    return 0;
}

int main(void) {
    const size_t N = 10000000;
    Registro *aos = malloc(N * sizeof *aos);
    int64_t *col = malloc(N * sizeof *col);
    srand(9);
    for (size_t i = 0; i < N; i++) {
        int64_t v = 500000 + rand() % 14500000;
        aos[i] = (Registro){ (uint32_t)i, 0x1A1, v, v / 4, v / 10 };
        col[i] = v;
    }
    double ta[7], tc[7];
    int64_t sa = 0, sc = 0;
    for (int r = 0; r < 7; r++) {
        double t = ahora(); sumar_aos(aos, N, &sa); ta[r] = ahora() - t;
        t = ahora(); sumar_columna(col, N, &sc); tc[r] = ahora() - t;
    }
    qsort(ta, 7, sizeof(double), cmp);
    qsort(tc, 7, sizeof(double), cmp);
    printf("Suma de ingresos de 10 millones de registros (mediana de 7)\n");
    printf("%-34s %8s %10s %12s\n", "Organizacion", "bytes", "memoria", "tiempo");
    printf("----------------------------------------------------------------\n");
    printf("%-34s %8zu %7zu MB %9.2f ms\n", "Estructuras (AoS), C -O2", sizeof(Registro), N * sizeof(Registro) >> 20, ta[3] * 1e3);
    printf("%-34s %8d %7zu MB %9.2f ms\n", "Columna (SoA), sumar_columna asm", 8, N * 8 >> 20, tc[3] * 1e3);
    printf("Razon: %.1fx   sumas iguales: %s\n", ta[3] / tc[3], sa == sc ? "si" : "NO");
    return 0;
}
