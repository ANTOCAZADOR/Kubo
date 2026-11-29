<?php

namespace Tests\Feature;

use App\Models\Product;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class ProductTest extends TestCase
{
    use RefreshDatabase;

    private function authResponde(int $status): void
    {
        Http::fake([
            '*/api/user' => Http::response(
                $status === 200
                    ? ['id' => 1, 'name' => 'Test', 'email' => 't@test.com']
                    : ['message' => 'x'],
                $status
            ),
        ]);
    }

    private function crearProducto(): Product
    {
        return Product::create([
            'name'        => 'Mouse',
            'description' => 'Inalambrico',
            'price'       => 349.50,
            'stock'       => 50,
        ]);
    }

    public function test_sin_token_responde_401_y_no_consulta_a_auth(): void
    {
        Http::fake();

        $this->getJson('/api/products')->assertUnauthorized();

        Http::assertNothingSent();
    }

    public function test_con_token_valido_lista_los_productos(): void
    {
        $this->authResponde(200);
        $this->crearProducto();

        $this->withToken('token-valido')->getJson('/api/products')
            ->assertOk()
            ->assertJsonCount(1)
            ->assertJsonPath('0.name', 'Mouse');

        Http::assertSent(fn ($r) => str_ends_with($r->url(), '/api/user')
            && $r->hasHeader('Authorization', 'Bearer token-valido'));
    }

    public function test_muestra_un_producto_y_responde_404_si_no_existe(): void
    {
        $this->authResponde(200);
        $producto = $this->crearProducto();

        $this->withToken('t')->getJson('/api/products/' . $producto->id)
            ->assertOk()
            ->assertJsonPath('stock', 50);

        $this->withToken('t')->getJson('/api/products/999')->assertNotFound();
    }

    public function test_token_rechazado_por_auth_responde_401(): void
    {
        $this->authResponde(401);

        $this->withToken('malo')->getJson('/api/products')
            ->assertUnauthorized()
            ->assertJsonPath('error', 'Token inválido o expirado');
    }

    public function test_auth_con_error_5xx_responde_503(): void
    {
        $this->authResponde(500);

        $this->withToken('t')->getJson('/api/products')->assertStatus(503);
    }

    public function test_auth_caido_responde_503(): void
    {
        Http::fake(fn () => throw new ConnectionException('auth caido'));

        $this->withToken('t')->getJson('/api/products')
            ->assertStatus(503)
            ->assertJsonPath('error', 'Servicio de autenticación no disponible');
    }

    public function test_health_responde_ok(): void
    {
        $this->getJson('/api/health')->assertOk()->assertJsonPath('status', 'ok');
    }

    public function test_ready_verifica_la_base(): void
    {
        $this->getJson('/api/ready')->assertOk()->assertJsonPath('database', 'up');
    }
}
