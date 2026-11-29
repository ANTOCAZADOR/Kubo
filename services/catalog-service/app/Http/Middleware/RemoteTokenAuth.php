<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Symfony\Component\HttpFoundation\Response;

class RemoteTokenAuth
{
    public function handle(Request $request, Closure $next): Response
    {
        $token = $request->bearerToken();

        if (!$token) {
            return response()->json(['error' => 'Token requerido'], 401);
        }

        $ttl = (int) config('auth_remote.cache_ttl');
        $key = 'auth_remote:' . hash('sha256', $token);
        $user = $ttl > 0 ? Cache::get($key) : null;

        if ($user === null) {
            try {
                $response = Http::withToken($token)
                    ->acceptJson()
                    ->connectTimeout(config('auth_remote.connect_timeout'))
                    ->timeout(config('auth_remote.timeout'))
                    ->get(rtrim(config('auth_remote.url'), '/') . '/api/user');
            } catch (ConnectionException $e) {
                Log::error('auth-service inalcanzable: ' . $e->getMessage());

                return response()->json(['error' => 'Servicio de autenticación no disponible'], 503);
            }

            if ($response->status() === 401) {
                return response()->json(['error' => 'Token inválido o expirado'], 401);
            }

            if (!$response->successful()) {
                Log::error('auth-service respondió con estado ' . $response->status());

                return response()->json(['error' => 'Servicio de autenticación no disponible'], 503);
            }

            $user = $response->json();

            if ($ttl > 0) {
                Cache::put($key, $user, $ttl);
            }
        }

        $request->attributes->set('auth_user', $user);

        return $next($request);
    }
}