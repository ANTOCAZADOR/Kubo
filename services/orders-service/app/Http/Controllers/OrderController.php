<?php

namespace App\Http\Controllers;

use App\Models\Order;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

class OrderController extends Controller
{
    public function index(Request $request)
    {
        $user = $request->attributes->get('auth_user');

        return response()->json(
            Order::where('user_id', $user['id'])->orderByDesc('id')->get()
        );
    }

    public function store(Request $request)
    {
        $data = $request->validate([
            'product_id' => 'required|integer|min:1',
            'quantity'   => 'required|integer|min:1|max:100',
        ]);

        $user = $request->attributes->get('auth_user');

        try {
            $response = Http::withToken($request->bearerToken())
                ->acceptJson()
                ->connectTimeout(config('catalog.connect_timeout'))
                ->timeout(config('catalog.timeout'))
                ->get(rtrim(config('catalog.url'), '/') . '/api/products/' . $data['product_id']);
        } catch (ConnectionException $e) {
            Log::error('catalog-service inalcanzable: ' . $e->getMessage());

            return response()->json(['error' => 'Catálogo no disponible, intenta más tarde'], 503);
        }

        if ($response->status() === 404) {
            return response()->json(['error' => 'Producto no encontrado'], 404);
        }

        if ($response->status() === 401) {
            return response()->json(['error' => 'Token inválido o expirado'], 401);
        }

        if (!$response->successful()) {
            Log::error('catalog-service respondió con estado ' . $response->status());

            return response()->json(['error' => 'Catálogo no disponible, intenta más tarde'], 503);
        }

        $product = $response->json();

        if ($product['stock'] < $data['quantity']) {
            return response()->json([
                'error'     => 'Stock insuficiente',
                'available' => $product['stock'],
            ], 422);
        }

        $unitPrice = (float) $product['price'];

        $order = Order::create([
            'user_id'      => $user['id'],
            'product_id'   => $product['id'],
            'product_name' => $product['name'],
            'unit_price'   => $unitPrice,
            'quantity'     => $data['quantity'],
            'total'        => round($unitPrice * $data['quantity'], 2),
            'status'       => 'created',
        ]);

        return response()->json($order, 201);
    }
}