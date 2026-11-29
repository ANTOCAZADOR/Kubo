<?php

use App\Http\Controllers\OrderController;
use Illuminate\Support\Facades\Route;

Route::middleware('auth.remote')->group(function () {
    Route::get('/orders', [OrderController::class, 'index']);
    Route::post('/orders', [OrderController::class, 'store']);
});
Route::get('/health', [\App\Http\Controllers\HealthController::class, 'live']);
Route::get('/ready', [\App\Http\Controllers\HealthController::class, 'ready']);
