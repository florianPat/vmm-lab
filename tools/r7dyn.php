<?php
header('Content-Type: application/json');
echo json_encode(['t' => microtime(true), 'n' => array_sum(range(1, 200)), 'id' => bin2hex(random_bytes(4))]);
