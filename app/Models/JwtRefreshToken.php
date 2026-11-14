<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Refresh token emitido a la app móvil. Solo se guarda su jti, no el token.
 */
class JwtRefreshToken extends Model
{
    protected $table = 'jwt_refresh_tokens';

    protected $primaryKey = 'jti';

    public $incrementing = false;

    protected $keyType = 'string';

    public $timestamps = false;

    protected $fillable = ['jti', 'id_usuario', 'dispositivo', 'creado_en', 'vence_en', 'revocado_en'];

    protected function casts(): array
    {
        return [
            'creado_en' => 'datetime',
            'vence_en' => 'datetime',
            'revocado_en' => 'datetime',
        ];
    }

    public function usuario(): BelongsTo
    {
        return $this->belongsTo(User::class, 'id_usuario', 'id_usuario');
    }

    /**
     * Sin revocar y sin vencer.
     */
    public function scopeVigentes(Builder $query): Builder
    {
        return $query->whereNull('revocado_en')->where('vence_en', '>', now());
    }

    public function estaVigente(): bool
    {
        return $this->revocado_en === null && $this->vence_en->isFuture();
    }
}
