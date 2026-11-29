<?php

namespace Tests\Feature;

use App\Models\Order;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class OrderTest extends TestCase
{
    use RefreshDatabase;

    private function servicios(int $catalogStatus = 200, ?array $producto = null): void
    {
        $producto ??= ['id' => 2, 'name' => 'Mouse', 'price' => '349.50', 'stock' => 50];

        Http::fake([
            '*/api/user'       => Http::response(['id' => 1, 'name' => 'Test', 'email' => 't@test.com'], 200),
            '*/api/products/*' => Http::response($catalogStatus === 200 ? $producto : [], $catalogStatus),
        ]);
    }

    private function pedir(array $datos)
    {
        return $this->withToken('token-valido')->postJson('/api/orders', $datos);
    }

    public function test_sin_token_responde_401(): void
    {
        $this->postJson('/api/orders', ['product_id' => 2, 'quantity' => 1])->assertUnauthorized();
    }

    public function test_crea_el_pedido_con_el_total_correcto(): void
    {
        $this->servicios();

        $this->pedir(['product_id' => 2, 'quantity' => 2])
            ->assertCreated()
            ->assertJsonPath('total', '699.00')
            ->assertJsonPath('product_name', 'Mouse');

        $this->assertDatabaseHas('orders', ['user_id' => 1, 'product_id' => 2, 'quantity' => 2]);

        Http::assertSent(fn ($r) => str_contains($r->url(), '/api/products/2')
            && $r->hasHeader('Authorization', 'Bearer token-valido'));
    }

    public function test_producto_inexistente_responde_404(): void
    {
        $this->servicios(404);

        $this->pedir(['product_id' => 999, 'quantity' => 1])
            ->assertNotFound()
            ->assertJsonPath('error', 'Producto no encontrado');

        $this->assertDatabaseCount('orders', 0);
    }

    public function test_stock_insuficiente_responde_422_con_disponibles(): void
    {
        $this->servicios(200, ['id' => 2, 'name' => 'Mouse', 'price' => '349.50', 'stock' => 1]);

        $this->pedir(['product_id' => 2, 'quantity' => 5])
            ->assertStatus(422)
            ->assertJsonPath('available', 1);

        $this->assertDatabaseCount('orders', 0);
    }

    public function test_catalogo_con_error_responde_503(): void
    {
        $this->servicios(500);

        $this->pedir(['product_id' => 2, 'quantity' => 1])->assertStatus(503);

        $this->assertDatabaseCount('orders', 0);
    }

    public function test_catalogo_caido_responde_503(): void
    {
        Http::fake(function (Request $request) {
            if (str_contains($request->url(), '/api/user')) {
                return Http::response(['id' => 1, 'name' => 'Test', 'email' => 't@test.com'], 200);
            }

            throw new ConnectionException('catalogo caido');
        });

        $this->pedir(['product_id' => 2, 'quantity' => 1])
            ->assertStatus(503)
            ->assertJsonPath('error', 'Catálogo no disponible, intenta más tarde');
    }

    public function test_auth_caido_responde_503(): void
    {
        Http::fake(fn () => throw new ConnectionException('auth caido'));

        $this->pedir(['product_id' => 2, 'quantity' => 1])
            ->assertStatus(503)
            ->assertJsonPath('error', 'Servicio de autenticación no disponible');
    }

    public function test_datos_invalidos_responden_422(): void
    {
        $this->servicios();

        $this->pedir(['product_id' => 2])->assertStatus(422);
    }

    public function test_lista_solo_los_pedidos_del_usuario(): void
    {
        $this->servicios();

        foreach ([1, 2] as $userId) {
            Order::create([
                'user_id'      => $userId,
                'product_id'   => 2,
                'product_name' => 'Mouse',
                'unit_price'   => 349.50,
                'quantity'     => 1,
                'total'        => 349.50,
                'status'       => 'created',
            ]);
        }

        $this->withToken('token-valido')->getJson('/api/orders')
            ->assertOk()
            ->assertJsonCount(1)
            ->assertJsonPath('0.user_id', 1);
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
