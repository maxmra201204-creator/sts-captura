# sts-captura

Captura y almacenamiento de datos numéricos en ensamblador x86-64 (NASM) para
**Smart Tax System** de CivicFlow Tech, con integración a Laravel y MySQL.

El programa lee declaraciones en CSV, valida cada número sin usar punto flotante,
guarda los montos como enteros en centavos en columnas contiguas de memoria y entrega
los registros normalizados para la base de datos, con los errores por número de línea.

| Archivo | Contenido |
|---|---|
| `src/captura.asm` | `parsear_entero`, `parsear_monto`, `capturar` (tabla en columnas) y `sumar_columna` |
| `src/main.asm` | Programa sin libc: lectura con `mmap`/`read`, columnas, salida normalizada o `--resumen` |
| `php/CapturaFiscal.php`, `php/importar.php` | Ejecuta la captura e inserta en MySQL o SQLite, y verifica los totales |
| `laravel/` | Servicio, comando `php artisan impuestos:capturar` y migración |
| `pruebas/referencia.py` | Las mismas reglas en Python, para comparar |
| `pruebas/prueba_captura.py` | ~1 millón de verificaciones contra la referencia |
| `pruebas/medicion_columnas.c`, `php/medicion_php.php` | Mediciones de tiempo y memoria |
| `gdb/memoria.gdb` | Muestra las columnas en memoria después de capturar |
| `datos/` | 2,000 declaraciones de prueba y las salidas esperadas |

## Formato de entrada

```
contribuyente,periodo,ingresos,deducciones,retenciones
585498,202603,118521.95,269.9,1185.21
```

- `contribuyente`: entero de 1 a 4,294,967,295.
- `periodo`: AAAAMM, año 2000–2099, mes 01–12.
- Montos: no negativos, con 0, 1 o 2 decimales; se guardan en centavos (`269.9` → `26990`).
- La primera línea se toma como encabezado si no empieza con un dígito. Acepta `\n` y `\r\n`.

Errores: 1 = número faltante o carácter no válido, 2 = número demasiado grande,
3 = más de 2 decimales, 4 = periodo no válido, 5 = no son 5 campos.

## Uso

```sh
make                                   # captura, libcaptura.so, medicion_columnas
./captura < datos/declaraciones.csv > normalizado.csv 2> errores.txt
./captura --resumen < datos/declaraciones.csv
make test                              # salidas exactas + pruebas + importación a SQLite
make medir                             # un millón de declaraciones contra PHP puro
gdb -q -batch -x gdb/memoria.gdb ./captura
```

## Docker y MySQL

```sh
docker build -t sts/captura .          # ensambla y ejecuta make test
docker compose up --build --exit-code-from importador   # MySQL 8.4 + captura + importación
```

GitHub Actions (`.github/workflows/ci.yml`) construye la imagen, importa a MySQL 8.4 y
compara el reporte con `datos/salida_esperada_importacion.txt`.
