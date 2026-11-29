<?php

namespace Database\Seeders;

use App\Models\Product;
use Illuminate\Database\Seeder;

class ProductSeeder extends Seeder
{
    public function run(): void
    {
        $products = [
            ['name' => 'Laptop 14"',        'description' => 'Ultraligera, 16 GB de RAM',   'price' => 14999.00, 'stock' => 10],
            ['name' => 'Mouse inalámbrico', 'description' => 'Ergonómico, batería 12 meses', 'price' => 349.50,   'stock' => 50],
            ['name' => 'Teclado mecánico',  'description' => 'Switches rojos, retroiluminado', 'price' => 1299.00, 'stock' => 25],
            ['name' => 'Monitor 27"',       'description' => 'IPS, 144 Hz',                  'price' => 5499.00,  'stock' => 8],
            ['name' => 'Audífonos',         'description' => 'Cancelación de ruido',         'price' => 2199.00,  'stock' => 30],
        ];

        foreach ($products as $product) {
            Product::updateOrCreate(['name' => $product['name']], $product);
        }
    }
}