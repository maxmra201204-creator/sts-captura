# Makefile - Captura y almacenamiento de datos numericos (Smart Tax System)
ASFLAGS = -f elf64 -g -F dwarf
CFLAGS  = -O2 -Wall

all: captura libcaptura.so medicion_columnas

%.o: src/%.asm
	nasm $(ASFLAGS) $< -o $@ -l $*.lst

# Programa de captura (estatico, sin libc)
captura: main.o captura.o
	ld -z noexecstack $^ -o $@

# Biblioteca compartida para las pruebas en Python (ctypes)
libcaptura.so: captura.o
	ld -shared -z noexecstack $< -o $@

medicion_columnas: pruebas/medicion_columnas.c captura.o
	gcc $(CFLAGS) $^ -o $@

# Pruebas: salidas exactas contra referencia.py, ~1 millon de casos aleatorios e importacion a SQLite
test: captura libcaptura.so
	./captura < datos/declaraciones.csv > salida_normalizado.csv 2> salida_errores.txt
	diff -u datos/salida_esperada_normalizado.csv salida_normalizado.csv
	diff -u datos/salida_esperada_errores.txt salida_errores.txt
	./captura --resumen < datos/declaraciones.csv 2>/dev/null > salida_resumen.txt
	diff -u datos/salida_esperada_resumen.txt salida_resumen.txt
	python3 pruebas/prueba_captura.py
	rm -f sts.sqlite
	php php/importar.php datos/declaraciones.csv > salida_importacion.txt
	diff -u datos/salida_esperada_importacion.txt salida_importacion.txt

# Mediciones: un millon de declaraciones contra PHP puro, y columnas contra estructuras
medir: captura medicion_columnas
	python3 pruebas/generar_datos.py 1000000 --limpio > /tmp/grande.csv
	php -d memory_limit=-1 php/medicion_php.php /tmp/grande.csv
	./medicion_columnas

clean:
	rm -f *.o *.lst *.so captura medicion_columnas sts.sqlite salida_*.txt salida_*.csv
	rm -rf pruebas/__pycache__

.PHONY: all test medir clean
