<?php
// Usage: php -n r7micro.php <label> <dir with composer.json and src/Controller>
[$_, $label, $dir] = $argv;
function m($label, $name, $fn) { $s = microtime(true); $fn(); printf("%s,%s,%.3f\n", $label, $name, microtime(true) - $s); }
m($label, 'stat_200k', function () use ($dir) { for ($i = 0; $i < 200000; $i++) { clearstatcache(); stat("$dir/composer.json"); } });
m($label, 'open_read_20k', function () use ($dir) { for ($i = 0; $i < 20000; $i++) { file_get_contents("$dir/composer.json"); } });
m($label, 'scandir_2k', function () use ($dir) { for ($i = 0; $i < 2000; $i++) { scandir("$dir/src/Controller"); } });
