<?php
/**
 * importar.php - Captura con ensamblador e importacion a MySQL (o SQLite para pruebas).
 *
 *   DB_DSN="mysql:host=db;dbname=sts" DB_USER=... DB_PASS=... php php/importar.php datos/declaraciones.csv
 *   php php/importar.php datos/declaraciones.csv          (SQLite en ../sts.sqlite)
 *
 * Inserta en lotes de 500 filas dentro de una transaccion y despues comprueba que
 * los totales que calcula la base de datos sean iguales a los capturados.
 */
require __DIR__ . '/CapturaFiscal.php';

$archivo = $argv[1] ?? __DIR__ . '/../datos/declaraciones.csv';
$pdo = new PDO(getenv('DB_DSN') ?: 'sqlite:' . __DIR__ . '/../sts.sqlite',
               getenv('DB_USER') ?: null, getenv('DB_PASS') ?: null,
               [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);

$pdo->exec('CREATE TABLE IF NOT EXISTS declaraciones (
    contribuyente         BIGINT NOT NULL,
    periodo               INT    NOT NULL,
    ingresos_centavos     BIGINT NOT NULL,
    deducciones_centavos  BIGINT NOT NULL,
    retenciones_centavos  BIGINT NOT NULL)');
$pdo->exec('CREATE TABLE IF NOT EXISTS errores_captura (
    linea    INT          NOT NULL,
    mensaje  VARCHAR(80)  NOT NULL)');

$captura = (new CapturaFiscal(__DIR__ . '/../captura'))->capturar($archivo);
$registros = $captura['registros'];

$pdo->beginTransaction();
$pdo->exec('DELETE FROM declaraciones');
$pdo->exec('DELETE FROM errores_captura');
foreach (array_chunk($registros, 500) as $lote) {
    $sql = 'INSERT INTO declaraciones VALUES ' . implode(',', array_fill(0, count($lote), '(?,?,?,?,?)'));
    $pdo->prepare($sql)->execute(array_merge(...$lote));
}
$ins = $pdo->prepare('INSERT INTO errores_captura VALUES (?, ?)');
foreach ($captura['errores'] as $e) {
    $ins->execute($e);
}
$pdo->commit();

// Montos en centavos -> texto con comas, sin punto flotante
function pesos(int $c): string
{
    $s = $c < 0 ? '-' : '';
    $c = abs($c);
    return $s . number_format(intdiv($c, 100)) . '.' . str_pad((string) ($c % 100), 2, '0', STR_PAD_LEFT);
}

// MySQL devuelve SUM(BIGINT) como DECIMAL en texto: se convierte a int (cabe en 64 bits)
$filas = $pdo->query('SELECT periodo, COUNT(*) AS n, SUM(ingresos_centavos) AS ing,
                             SUM(ingresos_centavos - deducciones_centavos) AS base
                        FROM declaraciones GROUP BY periodo ORDER BY periodo')->fetchAll(PDO::FETCH_ASSOC);
$rechazadas = (int) $pdo->query('SELECT COUNT(*) FROM errores_captura')->fetchColumn();

$linea = str_repeat('-', 66);
echo "Smart Tax System - importacion a la base de datos\n";
printf("Registros insertados: %s   Lineas rechazadas: %s\n%s\n", number_format(count($registros)), number_format($rechazadas), $linea);
printf("%-9s %14s %20s %20s\n", 'Periodo', 'Declaraciones', 'Ingresos (pesos)', 'Base (pesos)');
echo "$linea\n";
$tn = $ting = $tbase = 0;
foreach ($filas as $f) {
    printf("%-9s %14s %20s %20s\n", $f['periodo'], number_format((int) $f['n']), pesos((int) $f['ing']), pesos((int) $f['base']));
    $tn += (int) $f['n'];
    $ting += (int) $f['ing'];
    $tbase += (int) $f['base'];
}
echo "$linea\n";
printf("%-9s %14s %20s %20s\n", 'TOTAL', number_format($tn), pesos($ting), pesos($tbase));

// Verificacion: lo que guardo la base contra lo que entrego la captura
$esperado = [count($registros), array_sum(array_column($registros, 2)),
             array_sum(array_column($registros, 2)) - array_sum(array_column($registros, 3))];
$ok = [$tn, $ting, $tbase] === $esperado && $rechazadas === count($captura['errores']);
echo $ok ? "Verificacion: los totales de la base coinciden con la captura\n"
         : "Verificacion: DIFERENCIA entre la base y la captura\n";
exit($ok ? 0 : 1);
