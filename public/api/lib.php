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

function is_name(string $name): bool
{
    return preg_match('/^[^\p{Cc}]{1,40}$/uD', $name) === 1;
}

/** The address invites are sent from, or '' when email is not set up. */
function mail_from(array $config): string
{
    $from = text($config, 'mail_from');
    $valid = preg_match('/^[a-z0-9._-]+@[a-z0-9.-]+$/iD', $from) === 1
        && filter_var($from, FILTER_VALIDATE_EMAIL) !== false;
    return $valid && $from !== 'raza@example.com' && function_exists('mail') ? $from : '';
}

// Limits are counted in small temporary files, since there is no database. Each file holds the
// times of recent events and stays locked until it is saved or the request ends.

/** @return array{resource, list<int>} the open file and the times within the last $window seconds */
function open_times(string $name, array $config, int $window): array
{
    $key = hash_hmac('sha256', $name, $config['livekit_api_secret']);
    $file = fopen(sys_get_temp_dir() . "/raza-guesses-$key", 'c+');
    if ($file === false || !flock($file, LOCK_EX)) {
        respond(500, ['error' => 'server']);
    }
    $since = time() - $window;
    $times = array_filter(
        (array) json_decode((string) stream_get_contents($file), true),
        static fn($time) => is_int($time) && $time > $since,
    );
    return [$file, array_values($times)];
}

/** @param resource $file */
function save_times($file, array $times): void
{
    rewind($file);
    ftruncate($file, 0);
    fwrite($file, json_encode($times));
    fclose($file);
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
