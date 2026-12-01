<?php

namespace App\Services;

use RuntimeException;

/**
 * Ejecuta el programa de captura en ensamblador y devuelve los registros validados
 * (montos en centavos) y los errores por linea. Ruta del binario en config/services.php:
 *   'captura' => ['binario' => env('CAPTURA_BINARIO', base_path('bin/captura'))]
 */
class CapturaFiscal
{
    public function __construct(private ?string $binario = null)
    {
        $this->binario ??= config('services.captura.binario', base_path('bin/captura'));
    }

    /** @return array{registros: list<array{int,int,int,int,int}>, errores: list<array{int,string}>} */
    public function capturar(string $archivo): array
    {
        $proc = proc_open([$this->binario], [0 => ['file', $archivo, 'r'], 1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $tubos);
        if (! is_resource($proc)) {
            throw new RuntimeException("No se pudo ejecutar {$this->binario}");
        }
        $salida = stream_get_contents($tubos[1]);
        $errores = stream_get_contents($tubos[2]);
        fclose($tubos[1]);
        fclose($tubos[2]);
        if (proc_close($proc) !== 0) {
            throw new RuntimeException('La captura fallo: '.trim($errores));
        }

        $registros = [];
        foreach (explode("\n", rtrim($salida, "\n")) as $linea) {
            if ($linea !== '') {
                $registros[] = array_map('intval', explode(',', $linea));
            }
        }
        $lista = [];
        foreach (explode("\n", rtrim($errores, "\n")) as $linea) {
            if (preg_match('/^linea (\d+): (.*)$/', $linea, $m)) {
                $lista[] = [(int) $m[1], $m[2]];
            }
        }

        return ['registros' => $registros, 'errores' => $lista];
    }
}
