<?php

namespace Tests\Feature;

use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class AuthTest extends TestCase
{
    use RefreshDatabase;

    private function registrar(array $override = [])
    {
        return $this->postJson('/api/register', array_merge([
            'name' => 'Anton',
            'email' => 'anton@test.com',
            'password' => 'secret123',
            'password_confirmation' => 'secret123',
        ], $override));
    }

    public function test_register_devuelve_usuario_y_token(): void
    {
        $this->registrar()
            ->assertCreated()
            ->assertJsonStructure(['user' => ['id', 'name', 'email'], 'token']);

        $this->assertDatabaseHas('users', ['email' => 'anton@test.com']);
    }

    public function test_register_rechaza_correo_repetido(): void
    {
        $this->registrar()->assertCreated();
        $this->registrar()->assertStatus(422);
    }

    public function test_login_correcto_devuelve_token(): void
    {
        $this->registrar();

        $this->postJson('/api/login', ['email' => 'anton@test.com', 'password' => 'secret123'])
            ->assertOk()
            ->assertJsonStructure(['user', 'token']);
    }

    public function test_login_con_contrasena_incorrecta_responde_401(): void
    {
        $this->registrar();

        $this->postJson('/api/login', ['email' => 'anton@test.com', 'password' => 'mala'])
            ->assertUnauthorized();
    }

    public function test_user_sin_token_responde_401(): void
    {
        $this->getJson('/api/user')->assertUnauthorized();
    }

    public function test_user_con_token_devuelve_el_usuario(): void
    {
        $token = $this->registrar()->json('token');

        $this->withToken($token)->getJson('/api/user')
            ->assertOk()
            ->assertJsonPath('email', 'anton@test.com');
    }

    public function test_logout_revoca_el_token(): void
    {
        $token = $this->registrar()->json('token');
        $this->assertDatabaseCount('personal_access_tokens', 1);

        $this->withToken($token)->postJson('/api/logout')->assertOk();

        $this->assertDatabaseCount('personal_access_tokens', 0);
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