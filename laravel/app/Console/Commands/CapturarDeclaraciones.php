<?php

namespace App\Console\Commands;

use App\Services\CapturaFiscal;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/**
 * php artisan impuestos:capturar storage/app/declaraciones.csv
 */
class CapturarDeclaraciones extends Command
{
    protected $signature = 'impuestos:capturar {archivo : CSV con contribuyente,periodo,ingresos,deducciones,retenciones}';

    protected $description = 'Captura declaraciones con el modulo en ensamblador y las guarda en MySQL';

    public function handle(CapturaFiscal $captura): int
    {
        $resultado = $captura->capturar($this->argument('archivo'));

        DB::transaction(function () use ($resultado) {
            foreach (array_chunk($resultado['registros'], 500) as $lote) {
                DB::table('declaraciones')->insert(array_map(fn ($r) => [
                    'contribuyente' => $r[0],
                    'periodo' => $r[1],
                    'ingresos_centavos' => $r[2],
                    'deducciones_centavos' => $r[3],
                    'retenciones_centavos' => $r[4],
                ], $lote));
            }
            foreach ($resultado['errores'] as [$linea, $mensaje]) {
                DB::table('errores_captura')->insert(['linea' => $linea, 'mensaje' => $mensaje]);
            }
        });

        $this->info(sprintf('%d registros guardados, %d lineas rechazadas',
            count($resultado['registros']), count($resultado['errores'])));

        return self::SUCCESS;
    }
}
