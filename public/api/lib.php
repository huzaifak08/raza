<?php

declare(strict_types=1);

// Shared by the endpoints in this folder. Prints nothing when opened directly.

/** On cPanel: <account home>/raza-config/config.php. On your own PC: config.php in the project folder. */
function config_path(): string
{
    $server = dirname(__DIR__, 3) . '/raza-config/config.php';
    return is_file($server) ? $server : dirname(__DIR__, 2) . '/config.php';
}

/** @return array<string, mixed>|null null when the file is missing or broken */
function load_config(): ?array
{
    $path = config_path();
    $config = null;
    ob_start(); // a stray character before "<?php" in the config must not reach the visitor
    try {
        if (is_readable($path)) {
            $config = include $path;
        }
    } catch (Throwable) {
        // A typo in the config counts as a missing config.
    }
    ob_end_clean();
    return is_array($config) ? $config : null;
}

function respond(int $status, array $body): never
{
    http_response_code($status);
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    echo json_encode($body);
    exit;
}

/** @return array<string, mixed> the JSON body of a POST request */
function read_post(): array
{
    if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
        respond(405, ['error' => 'method']);
    }
    $body = json_decode((string) file_get_contents('php://input', length: 4096), true);
    return is_array($body) ? $body : [];
}

function text(array $source, string $key): string
{
    return is_string($source[$key] ?? null) ? trim($source[$key]) : '';
}

/** Config with the LiveKit settings present, or a 503 response. */
function require_config(): array
{
    $config = load_config() ?? [];
    foreach (['livekit_url', 'livekit_api_key', 'livekit_api_secret'] as $key) {
        if (text($config, $key) === '') {
            respond(503, ['error' => 'not_configured']);
        }
    }
    return $config;
}

// A meeting ID is 20 random hex digits plus a 20-digit signature. The signature lets the server
// recognise its own meetings without a database, so nobody can invent one without the password.

function sign_meeting(string $random, array $config): string
{
    return substr(hash_hmac('sha256', "raza-meeting:$random", $config['livekit_api_secret']), 0, 20);
}

function new_meeting(array $config): string
{
    $random = bin2hex(random_bytes(10));
    return $random . sign_meeting($random, $config);
}

function is_meeting(string $id, array $config): bool
{
    return preg_match('/^[0-9a-f]{40}$/D', $id) === 1
        && hash_equals(sign_meeting(substr($id, 0, 20), $config), substr($id, 20));
}

function base64url(string $data): string
{
    return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
}

function sign_jwt(array $claims, string $secret): string
{
    $flags = JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE;
    $input = base64url(json_encode(['alg' => 'HS256', 'typ' => 'JWT'], $flags))
        . '.' . base64url(json_encode($claims, $flags));
    return $input . '.' . base64url(hash_hmac('sha256', $input, $secret, true));
}
