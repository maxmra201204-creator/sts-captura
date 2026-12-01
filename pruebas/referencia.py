"""referencia.py - las mismas reglas de captura.asm escritas en Python (para comparar)."""
INT64_MAX = 2**63 - 1
TERMINA = (b',', b'\n', b'\r')

def _termina(s, i):
    return i >= len(s) or s[i:i + 1] in TERMINA

def parsear_entero(s, i, maximo):
    """Devuelve (codigo, valor, nueva_posicion)."""
    j = i
    while j < len(s) and 48 <= s[j] <= 57:
        j += 1
    if j == i:
        return 1, 0, i
    v = int(s[i:j])
    if v >= 2**64:
        return 2, 0, i
    if not _termina(s, j):
        return 1, 0, i
    if v > maximo:
        return 2, 0, i
    return 0, v, j

def parsear_monto(s, i):
    j = i
    while j < len(s) and 48 <= s[j] <= 57:
        j += 1
    if j == i:
        return 1, 0, i
    entero = int(s[i:j])
    if entero > INT64_MAX:
        return 2, 0, i
    dec, nd = 0, 0
    if j < len(s) and s[j:j + 1] == b'.':
        if entero * 100 > INT64_MAX:
            return 2, 0, i
        j += 1
        k = j
        while j < len(s) and 48 <= s[j] <= 57:
            if j - k == 2:
                return 3, 0, i
            j += 1
        nd = j - k
        if nd == 0:
            return 1, 0, i
        dec = int(s[k:j]) * (10 if nd == 1 else 1)
    v = entero * 100 + dec
    if v > INT64_MAX:
        return 2, 0, i
    if not _termina(s, j):
        return 1, 0, i
    return 0, v, j

def capturar(datos: bytes):
    """Devuelve (registros, errores) con registros = [(id, periodo AAAAMM, ing, ded, ret)]."""
    registros, errores = [], []
    lineas = datos.split(b'\n')
    if datos.endswith(b'\n'):
        lineas.pop()
    for n, l in enumerate(lineas, 1):
        if l == b'' or l[:1] == b'\r':
            continue
        if n == 1 and not (48 <= l[0] <= 57):
            continue
        cod, ident, i = parsear_entero(l, 0, 0xFFFFFFFF)
        if cod == 0 and ident == 0:
            cod = 1
        campos = []
        if cod == 0:
            cod = 0 if i < len(l) and l[i:i + 1] == b',' else 5
            i += 1
        if cod == 0:
            cod, per, i = parsear_entero(l, i, 999999)
            if cod == 2:
                cod = 4
            elif cod == 0:
                anio, mes = divmod(per, 100)
                if not (2000 <= anio <= 2099 and 1 <= mes <= 12):
                    cod = 4
        for k in range(3):
            if cod:
                break
            if k > 0 or True:
                if i < len(l) and l[i:i + 1] == b',':
                    i += 1
                else:
                    cod = 5
                    break
            cod, v, i = parsear_monto(l, i)
            campos.append(v)
        if cod == 0 and i < len(l) and l[i:i + 1] == b',':
            cod = 5
        if cod:
            errores.append((n, cod))
        else:
            registros.append((ident, per, *campos))
    return registros, errores

MENSAJES = {1: 'falta un numero o hay un caracter no valido', 2: 'el numero es demasiado grande',
            3: 'el monto tiene mas de 2 decimales', 4: 'periodo no valido (AAAAMM, 2000-2099, mes 01-12)',
            5: 'se esperaban 5 campos'}
