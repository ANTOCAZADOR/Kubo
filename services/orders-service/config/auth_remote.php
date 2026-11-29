<?php

return [
    'url'             => env('AUTH_SERVICE_URL', 'http://auth-service'),
    'timeout'         => (float) env('AUTH_TIMEOUT', 3),
    'connect_timeout' => (float) env('AUTH_CONNECT_TIMEOUT', 1),
    'cache_ttl'       => (int) env('AUTH_CACHE_TTL', 0),
];