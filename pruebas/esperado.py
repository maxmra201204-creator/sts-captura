"""esperado.py - escribe las salidas esperadas de datos/declaraciones.csv usando referencia.py
(no el programa en ensamblador), para que make test compare contra un calculo independiente."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import referencia as ref

datos = open('datos/declaraciones.csv', 'rb').read()
regs, errores = ref.capturar(datos)

def monto(c):
    signo = '-' if c < 0 else ''
    c = abs(c)
    return f'${signo}{c // 100:,}.{c % 100:02d}'

with open('datos/salida_esperada_normalizado.csv', 'w') as f:
    f.writelines(f'{i},{p},{a},{b},{c}\n' for i, p, a, b, c in regs)
with open('datos/salida_esperada_errores.txt', 'w') as f:
    f.writelines(f'linea {n}: {ref.MENSAJES[c]}\n' for n, c in errores)
ing, ded, ret = (sum(r[k] for r in regs) for k in (2, 3, 4))
lineas = len(regs) + len(errores)
filas = [('Bytes de entrada', f'{len(datos):,}'), ('Registros validos', f'{len(regs):,}'),
         ('Registros rechazados', f'{len(errores):,}'), ('Memoria en columnas (bytes)', f'{30 * len(regs):,}'),
         ('Bytes por registro: texto / columnas', f'{len(datos) // lineas if lineas else 0} / 30'),
         ('Total ingresos', monto(ing)), ('Total deducciones', monto(ded)), ('Total retenciones', monto(ret)),
         ('Base gravable (ingresos - deducciones)', monto(ing - ded))]
with open('datos/salida_esperada_resumen.txt', 'w') as f:
    f.write('Smart Tax System - captura de datos numericos\n' + '-' * 50 + '\n')
    f.writelines(f'{a:<40}{b}\n' for a, b in filas)
print(f'{len(regs)} registros, {len(errores)} errores')

# Reporte que debe imprimir php/importar.php (SQLite o MySQL)
porper = {}
for i, p, a, b, c in regs:
    n0, a0, b0 = porper.get(p, (0, 0, 0))
    porper[p] = (n0 + 1, a0 + a, b0 + a - b)
def pesos(c):
    return ('-' if c < 0 else '') + f'{abs(c) // 100:,}.{abs(c) % 100:02d}'
lin = '-' * 66
with open('datos/salida_esperada_importacion.txt', 'w') as f:
    f.write('Smart Tax System - importacion a la base de datos\n')
    f.write(f'Registros insertados: {len(regs):,}   Lineas rechazadas: {len(errores):,}\n{lin}\n')
    f.write(f"{'Periodo':<9} {'Declaraciones':>14} {'Ingresos (pesos)':>20} {'Base (pesos)':>20}\n{lin}\n")
    for p in sorted(porper):
        n0, a0, b0 = porper[p]
        f.write(f'{p:<9} {n0:>14,} {pesos(a0):>20} {pesos(b0):>20}\n')
    f.write(f"{lin}\n{'TOTAL':<9} {len(regs):>14,} {pesos(ing):>20} {pesos(ing - ded):>20}\n")
    f.write('Verificacion: los totales de la base coinciden con la captura\n')
