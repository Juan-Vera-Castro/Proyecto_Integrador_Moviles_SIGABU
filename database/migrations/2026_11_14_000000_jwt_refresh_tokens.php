<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Refresh tokens de la app móvil (JWT). El access_token no se guarda: se valida por su
     * firma y su vencimiento. Del refresh_token solo se guarda su identificador (jti), nunca el
     * token, para poder revocarlo al cerrar sesión y usarlo una sola vez (rotación).
     *
     * Aditiva: solo crea una tabla nueva. Corre en PostgreSQL y en SQLite (pruebas y E2E).
     */
    public function up(): void
    {
        if (! Schema::hasTable('jwt_refresh_tokens')) {
            Schema::create('jwt_refresh_tokens', function (Blueprint $table) {
                $table->uuid('jti')->primary();
                $table->uuid('id_usuario')->index();
                $table->string('dispositivo', 100)->nullable();
                $table->timestamp('creado_en')->useCurrent();
                $table->timestamp('vence_en');
                $table->timestamp('revocado_en')->nullable();

                $table->foreign('id_usuario')->references('id_usuario')->on('usuarios')->cascadeOnDelete();
            });
        }

        if (DB::getDriverName() === 'pgsql') {
            DB::unprepared(<<<'SQL'
                DO $$ BEGIN
                    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sigabu_app') THEN
                        GRANT SELECT, INSERT, UPDATE, DELETE ON public.jwt_refresh_tokens TO sigabu_app;
                    END IF;

                    -- Solo en Supabase: bloquea el acceso por su API pública, como las demás tablas.
                    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                        ALTER TABLE public.jwt_refresh_tokens ENABLE ROW LEVEL SECURITY;
                        DROP POLICY IF EXISTS sin_acceso_api ON public.jwt_refresh_tokens;
                        CREATE POLICY sin_acceso_api ON public.jwt_refresh_tokens AS RESTRICTIVE FOR ALL TO anon, authenticated USING (false) WITH CHECK (false);
                    END IF;
                END $$;
            SQL);
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('jwt_refresh_tokens');
    }
};
