# gdb -q -batch -x gdb/memoria.gdb ./captura
# Entra a capturar(), la deja terminar (finish) y muestra como quedaron los datos en memoria.
set pagination off
set confirm off
break capturar
run < datos/ejemplo.csv > /dev/null 2> /dev/null
finish
printf "Registros guardados (tabla.n):   %d\n", *(long *)&tabla
printf "Capacidad (tabla.cap):           %d\n", *((long *)&tabla + 1)
printf "Lineas con error:                %d\n\n", *(long *)&total_errores
printf "Columna id (uint32, 4 bytes c/u):\n"
x/4uw *((long *)&tabla + 2)
printf "\nColumna periodo (uint16: (anio-2000)<<4 | mes):\n"
x/4xh *((long *)&tabla + 3)
printf "\nColumna ingresos (int64 en centavos):\n"
x/4dg *((long *)&tabla + 4)
printf "\nColumna deducciones (int64 en centavos):\n"
x/4dg *((long *)&tabla + 5)
printf "\nErrores registrados {linea, codigo}:\n"
x/4uw &errores
kill
