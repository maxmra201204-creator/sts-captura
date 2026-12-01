"""prueba_captura.py - compara captura.asm (biblioteca y programa) con referencia.py."""
import ctypes, os, random, subprocess, sys
import referencia as ref

AQUI = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.join(AQUI, '..')
lib = ctypes.CDLL(os.path.join(RAIZ, 'libcaptura.so'))
c_char_pp = ctypes.POINTER(ctypes.c_char_p)

class Tabla(ctypes.Structure):
    _fields_ = [('n', ctypes.c_uint64), ('cap', ctypes.c_uint64),
                ('id', ctypes.POINTER(ctypes.c_uint32)), ('periodo', ctypes.POINTER(ctypes.c_uint16)),
                ('ingresos', ctypes.POINTER(ctypes.c_int64)), ('deducciones', ctypes.POINTER(ctypes.c_int64)),
                ('retenciones', ctypes.POINTER(ctypes.c_int64))]

lib.parsear_entero.argtypes = [ctypes.POINTER(ctypes.c_void_p), ctypes.c_void_p, ctypes.c_uint64, ctypes.POINTER(ctypes.c_uint64)]
lib.parsear_monto.argtypes = [ctypes.POINTER(ctypes.c_void_p), ctypes.c_void_p, ctypes.POINTER(ctypes.c_int64)]
lib.capturar.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(Tabla), ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)]
lib.capturar.restype = ctypes.c_size_t
lib.sumar_columna.argtypes = [ctypes.POINTER(ctypes.c_int64), ctypes.c_size_t, ctypes.POINTER(ctypes.c_int64)]

random.seed(2026)
total = fallas = 0

def revisar(nombre, obtenido, esperado, caso):
    global total, fallas
    total += 1
    if obtenido != esperado:
        fallas += 1
        if fallas <= 10:
            print(f'FALLA {nombre} {caso!r}: {obtenido!r} != {esperado!r}')

def asm_parsear(fn, s, *extra):
    buf = ctypes.create_string_buffer(s, len(s))
    base = ctypes.addressof(buf)
    p = ctypes.c_void_p(base)
    out = (ctypes.c_int64 if fn is lib.parsear_monto else ctypes.c_uint64)()
    cod = fn(ctypes.byref(p), base + len(s), *extra, ctypes.byref(out))
    return (cod, out.value, p.value - base) if cod == 0 else (cod, 0, 0)

def numero_raro():
    """Texto de prueba: numeros validos, limites, basura y casos de borde."""
    r = random.random()
    if r < 0.30:
        return str(random.randint(0, 10**random.randint(1, 13)))
    if r < 0.55:
        return f'{random.randint(0, 10**9)}.{random.randint(0, 99):0{random.choice([1, 2])}d}'
    return random.choice([
        '', '.', '.5', '5.', '-1', '+1', '1,5', '1.234', '00012.30', '1e5', ' 1', '1 ', '١٢',
        '9223372036854775807', '9223372036854775808', '92233720368547758.07', '92233720368547758.08',
        '92233720368547758', '92233720368547759', '18446744073709551615', '18446744073709551616',
        '4294967295', '4294967296', '0', '0.0', '0.00', '1.\r', '99' * 15,
        str(random.randint(0, 2**64 + 5)), f'{random.randint(0, 2**63)}.{random.randint(0, 99)}'])

# 1. Parsers sueltos con texto aleatorio seguido de un terminador
for _ in range(500_000):
    s = numero_raro().encode('utf-8') + random.choice([b'', b',', b'\n', b'\r\n', b'x', b'.', b'5'])
    maximo = random.choice([0xFFFFFFFF, 999999, 2**64 - 1])
    e = ref.parsear_entero(s, 0, maximo)
    revisar('parsear_entero', asm_parsear(lib.parsear_entero, s, maximo), e if e[0] == 0 else (e[0], 0, 0), s)
    m = ref.parsear_monto(s, 0)
    revisar('parsear_monto', asm_parsear(lib.parsear_monto, s), m if m[0] == 0 else (m[0], 0, 0), s)

# 2. Archivos completos: lineas validas mezcladas con lineas con errores
def linea_aleatoria():
    if random.random() < 0.7:
        return ','.join([str(random.randint(1, 4294967295)), f'{random.randint(2000, 2099)}{random.randint(1, 12):02d}',
                         *(f'{random.randint(0, 10**8)}.{random.randint(0, 99):02d}' for _ in range(3))])
    campos = [numero_raro() for _ in range(random.choice([3, 4, 5, 5, 5, 6]))]
    if random.random() < 0.5 and len(campos) > 1:
        campos[1] = random.choice(['202601', '199912', '210001', '202600', '202613', '20261', '2026010', 'abc'])
    return ','.join(campos)

def archivo_aleatorio(n):
    lineas = []
    if random.random() < 0.5:
        lineas.append('contribuyente,periodo,ingresos,deducciones,retenciones')
    for _ in range(n):
        lineas.append(random.choice(['', '\r']) if random.random() < 0.03 else linea_aleatoria())
    fin = random.choice(['\n', '\r\n'])
    texto = fin.join(lineas) + random.choice(['', fin])
    return texto.encode('utf-8')

def asm_capturar(datos):
    cap = datos.count(b'\n') + 1
    cols = [(ctypes.c_uint32 * cap)(), (ctypes.c_uint16 * cap)()] + [(ctypes.c_int64 * cap)() for _ in range(3)]
    t = Tabla(0, cap, *[ctypes.cast(c, ctypes.POINTER(type(c._type_()))) for c in cols])
    errs = (ctypes.c_uint32 * 2000)()
    nerr = ctypes.c_size_t()
    n = lib.capturar(datos, len(datos), ctypes.byref(t), errs, 1000, ctypes.byref(nerr))
    regs = [(cols[0][i], (cols[1][i] >> 4) * 100 + 200000 + (cols[1][i] & 15), cols[2][i], cols[3][i], cols[4][i]) for i in range(n)]
    errores = [(errs[2 * i], errs[2 * i + 1]) for i in range(min(nerr.value, 1000))]
    return regs, errores, nerr.value

def programa(datos, *args):
    p = subprocess.run([os.path.join(RAIZ, 'captura'), *args], input=datos, capture_output=True)
    return p.stdout.decode(), p.stderr.decode(), p.returncode

def salida_esperada(regs, errores):
    filas = ''.join(f'{i},{p},{a},{b},{c}\n' for i, p, a, b, c in regs)
    err = ''.join(f'linea {n}: {ref.MENSAJES[c]}\n' for n, c in errores[:1000])
    if len(errores) > 1000:
        err += f'... y {len(errores) - 1000} errores mas\n'
    return filas, err

for k in range(2000):
    datos = archivo_aleatorio(random.randint(0, 400))
    regs, errores = ref.capturar(datos)
    a_regs, a_err, a_nerr = asm_capturar(datos)
    revisar('capturar registros', a_regs, regs, k)
    revisar('capturar errores', (a_err, a_nerr), (errores[:1000], len(errores)), k)
    filas, err = salida_esperada(regs, errores)
    revisar('programa', programa(datos), (filas, err, 0), k)

# 3. Mas de 1,000 errores: el programa resume el resto
datos = b'x\n' * 1500 + b'1,202601,1,2,3\n'
regs, errores = ref.capturar(datos)
revisar('1500 errores', programa(datos), (*salida_esperada(regs, errores), 0), 'x*1500')

# 4. sumar_columna: suma exacta y deteccion de desbordamiento con JO
for _ in range(2000):
    v = [random.randint(-2**62, 2**62) for _ in range(random.randint(0, 50))]
    if random.random() < 0.3:
        v.append(random.choice([2**63 - 1, -2**63]))
    arr = (ctypes.c_int64 * max(len(v), 1))(*v)
    s = ctypes.c_int64()
    cod = lib.sumar_columna(arr, len(v), ctypes.byref(s))
    parcial, desb = 0, 0
    for x in v:
        parcial += x
        if not -2**63 <= parcial < 2**63:
            desb = 1
            break
    revisar('sumar_columna', (cod, s.value if not cod else None), (desb, parcial if not desb else None), len(v))

print(f'{total:,} verificaciones, {fallas} fallas')
sys.exit(1 if fallas else 0)
