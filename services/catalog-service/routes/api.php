<?php

use App\Http\Controllers\ProductController;
use Illuminate\Support\Facades\Route;

Route::middleware('auth.remote')->group(function () {
    Route::get('/products', [ProductController::class, 'index']);
    Route::get('/products/{id}', [ProductController::class, 'show']);
});
Route::get('/health', [\App\Http\Controllers\HealthController::class, 'live']);
Route::get('/ready', [\App\Http\Controllers\HealthController::class, 'ready']);
