<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Montos en centavos (BIGINT): sin errores de redondeo de punto flotante
        Schema::create('declaraciones', function (Blueprint $t) {
            $t->unsignedInteger('contribuyente');
            $t->unsignedMediumInteger('periodo');           // AAAAMM
            $t->bigInteger('ingresos_centavos');
            $t->bigInteger('deducciones_centavos');
            $t->bigInteger('retenciones_centavos');
            $t->index(['periodo', 'contribuyente']);
        });
        Schema::create('errores_captura', function (Blueprint $t) {
            $t->unsignedInteger('linea');
            $t->string('mensaje', 80);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('errores_captura');
        Schema::dropIfExists('declaraciones');
    }
};
