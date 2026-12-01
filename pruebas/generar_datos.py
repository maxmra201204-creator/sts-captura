"""generar_datos.py - genera declaraciones de prueba (deterministas) para Smart Tax System.

    python3 pruebas/generar_datos.py 2000 > datos/declaraciones.csv
    python3 pruebas/generar_datos.py 1000000 --limpio > /tmp/grande.csv   (mediciones)
"""
import random, sys

n = int(sys.argv[1])
limpio = '--limpio' in sys.argv
random.seed(9)
errores = ['{id},2026O1,15000.00,0,0', '{id},202613,1000,100,10', '{id},202601,1500.505,0,0',
           '{id},202601,-200,0,0', '{id},202601,1000,100', '{id},202601,1000,100,10,5',
           '{id},202601,99999999999999999.99,0,0', '{id},202601,$1500,0,0', '0,202601,10,1,1',
           '{id},202601,1 500,0,0']
out = sys.stdout
out.write('contribuyente,periodo,ingresos,deducciones,retenciones\n')
for i in range(n):
    ident = 100000 + random.randint(0, 899999)
    if not limpio and random.random() < 0.03:
        out.write(random.choice(errores).format(id=ident) + '\n')
        continue
    periodo = f'2026{random.randint(1, 12):02d}' if random.random() < 0.8 else f'2025{random.randint(1, 12):02d}'
    ingresos = random.randint(500_000, 15_000_000)          # 5,000 a 150,000 pesos en centavos
    deducciones = random.randint(0, ingresos // 3)
    retenciones = ingresos * random.choice([0, 0, 10, 1]) // 100 if random.random() < 0.6 else 0
    def txt(c):
        forma = random.random()
        if forma < 0.15 and c % 100 == 0:
            return str(c // 100)                             # sin decimales: 1500
        if forma < 0.25 and c % 10 == 0:
            return f'{c // 100}.{(c % 100) // 10}'           # un decimal: 1500.5
        return f'{c // 100}.{c % 100:02d}'
    out.write(f'{ident},{periodo},{txt(ingresos)},{txt(deducciones)},{txt(retenciones)}\n')
