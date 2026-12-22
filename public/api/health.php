<?php

declare(strict_types=1);

// Reports whether the server config is usable. Only ever outputs true or false, never a value.

// <account home>/raza-config/config.php, seen from <account home>/<site>/<app folder>/api
$path = dirname(__DIR__, 3) . '/raza-config/config.php';

$config = null;
ob_start(); // a stray character before "<?php" in the config must not reach the visitor
try {
    if (is_readable($path)) {
        $config = include $path;
    }
} catch (Throwable) {
    // A typo in the config is reported as config: false.
}
ob_end_clean();

$loaded = is_array($config);
$setting = static fn(string $key): string =>
    $loaded && is_string($config[$key] ?? null) ? $config[$key] : '';

header('Content-Type: application/json');
header('Cache-Control: no-store');
echo json_encode([
    'ok' => true,
    'config' => $loaded,
    'config_private' => $loaded && (fileperms($path) & 0077) === 0,
    'livekit' => preg_match('#^wss://[a-z0-9-]+(\.[a-z0-9-]+)*\.livekit\.cloud/?$#', $setting('livekit_url')) === 1
        && $setting('livekit_url') !== 'wss://your-project.livekit.cloud'
        && $setting('livekit_api_key') !== ''
        && $setting('livekit_api_secret') !== '',
    'team_password' => password_get_info($setting('team_password_hash'))['algo'] !== null,
]);
