<?php
/**
 * medicion_php.php - compara la captura en ensamblador con una captura en PHP puro
 * (mismas reglas de formato) sobre un archivo grande. Mide tiempo y memoria.
 *
 *   python3 pruebas/generar_datos.py 1000000 --limpio > /tmp/grande.csv
 *   php php/medicion_php.php /tmp/grande.csv
 */
$archivo = $argv[1];
$bytes = filesize($archivo);

// 1. Ensamblador: el programa completo (lee, valida, guarda en columnas, suma)
$t = hrtime(true);
exec(escapeshellarg(__DIR__ . '/../captura') . ' --resumen < ' . escapeshellarg($archivo) . ' 2>/dev/null', $resumen);
$t_asm = (hrtime(true) - $t) / 1e9;
preg_match('/Registros validos\s+([\d,]+)/', implode("\n", $resumen), $m);
$n_asm = (int) str_replace(',', '', $m[1]);

// 2. PHP puro: expresion regular por linea, centavos con operaciones de texto (sin float)
function centavos(string $s): int
{
    $p = strpos($s, '.');
    if ($p === false) {
        return (int) $s * 100;
    }
    return (int) substr($s, 0, $p) * 100 + (int) str_pad(substr($s, $p + 1), 2, '0');
}
$re = '/^(\d+),(\d{6}),(\d+(?:\.\d{1,2})?),(\d+(?:\.\d{1,2})?),(\d+(?:\.\d{1,2})?)\r?$/';
gc_collect_cycles();
$antes = memory_get_usage();
$t = hrtime(true);
$filas = [];
$f = fopen($archivo, 'r');
fgets($f);                                          // encabezado
while (($l = fgets($f)) !== false) {
    if (preg_match($re, rtrim($l, "\n"), $c)) {
        $per = (int) $c[2];
        $mes = $per % 100;
        if ($c[1] > 0 && $c[1] <= 4294967295 && $per >= 200001 && $per <= 209912 && $mes >= 1 && $mes <= 12) {
            $filas[] = [(int) $c[1], $per, centavos($c[3]), centavos($c[4]), centavos($c[5])];
        }
    }
}
fclose($f);
$suma = array_sum(array_column($filas, 2));
$t_php = (hrtime(true) - $t) / 1e9;
$mem_php = memory_get_usage() - $antes;
$n_php = count($filas);

printf("%-42s %12s %12s\n", 'Captura de ' . number_format($bytes / 1e6, 1) . ' MB', 'ensamblador', 'PHP puro');
echo str_repeat('-', 68), "\n";
printf("%-42s %12s %12s\n", 'Registros validos', number_format($n_asm), number_format($n_php));
printf("%-42s %10.2f s %10.2f s\n", 'Tiempo total', $t_asm, $t_php);
printf("%-42s %7.0f MB/s %7.0f MB/s\n", 'Velocidad', $bytes / $t_asm / 1e6, $bytes / $t_php / 1e6);
printf("%-42s %12s %12s\n", 'Memoria de los datos guardados', number_format(30 * $n_asm / 1e6, 1) . ' MB',
       number_format($mem_php / 1e6, 1) . ' MB');
printf("%-42s %12d %12d\n", 'Bytes por registro', 30, intdiv($mem_php, max($n_php, 1)));
preg_match('/Total ingresos\s+\$([\d,.]+)/', implode("\n", $resumen), $m);
$suma_asm = (int) str_replace([',', '.'], '', $m[1]);
printf("%-42s %12s\n", 'Suma de ingresos igual en ambos', $suma_asm === $suma ? 'si' : 'NO');
printf("%-42s %12s\n", 'Razon de tiempo (PHP / ensamblador)', number_format($t_php / $t_asm, 1) . 'x');
printf("%-42s %12s\n", 'Razon de memoria (PHP / ensamblador)', number_format($mem_php / (30 * $n_asm), 1) . 'x');
