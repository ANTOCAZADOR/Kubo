<?php

namespace App\Http\Controllers;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;

class HealthController extends Controller
{
    public function live()
    {
        return response()->json([
            'status'  => 'ok',
            'service' => config('app.name'),
        ]);
    }

    public function ready()
    {
        try {
            DB::connection()->getPdo();
            DB::select('select 1');
        } catch (\Throwable $e) {
            Log::error('readiness: base de datos no disponible: ' . $e->getMessage());

            return response()->json(['status' => 'error', 'database' => 'down'], 503);
        }

        return response()->json(['status' => 'ok', 'database' => 'up']);
    }
}
