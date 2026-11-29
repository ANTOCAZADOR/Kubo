<?php

return [
    'url'             => env('CATALOG_SERVICE_URL', 'http://catalog-service'),
    'timeout'         => (float) env('CATALOG_TIMEOUT', 3),
    'connect_timeout' => (float) env('CATALOG_CONNECT_TIMEOUT', 1),
];
