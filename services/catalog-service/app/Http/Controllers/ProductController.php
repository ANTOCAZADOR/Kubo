<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use App\Models\Product;

class ProductController extends Controller
{
    public function index()
    {
        return response()->json(Product::orderBy('id')->get());
    }

    public function show(int $id)
    {
        return response()->json(Product::findOrFail($id));
    }
}
