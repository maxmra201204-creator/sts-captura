<?php
/**
 * CapturaFiscal.php - ejecuta el programa en ensamblador (../captura) y entrega
 * los registros validados (montos en centavos, enteros) y los errores por linea.
 */
final class CapturaFiscal
{
    public function __construct(private string $programa) {}

    /** @return array{registros: list<array{int,int,int,int,int}>, errores: list<array{int,string}>} */
    public function capturar(string $archivo): array
    {
        $proc = proc_open([$this->programa], [0 => ['file', $archivo, 'r'], 1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $tubos);
        if (!is_resource($proc)) {
            throw new RuntimeException('no se pudo ejecutar ' . $this->programa);
        }
        $salida = stream_get_contents($tubos[1]);
        $errores = stream_get_contents($tubos[2]);
        fclose($tubos[1]);
        fclose($tubos[2]);
        if (proc_close($proc) !== 0) {
            throw new RuntimeException('captura fallo: ' . trim($errores));
        }
        $registros = [];
        foreach (explode("\n", rtrim($salida, "\n")) as $l) {
            if ($l !== '') {
                $registros[] = array_map('intval', explode(',', $l));
            }
        }
        $lista = [];
        foreach (explode("\n", rtrim($errores, "\n")) as $l) {
            if (preg_match('/^linea (\d+): (.*)$/', $l, $m)) {
                $lista[] = [(int) $m[1], $m[2]];
            }
        }
        return ['registros' => $registros, 'errores' => $lista];
    }
}
