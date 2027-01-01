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

/** Whether this is this server's own pass for the meeting, and has not run out. */
function is_pass(string $pass, string $meeting, array $config): bool
{
    return preg_match('/^(\d{1,10})-[0-9a-f]{20}$/D', $pass, $found) === 1
        && hash_equals(new_pass($meeting, (int) $found[1], $config), $pass)
        && ((int) $found[1] === 0 || (int) $found[1] > time());
}

/** Lets someone in without asking, until that time, or always with 0. */
function new_pass(string $meeting, int $until, array $config): string
{
    $signature = hash_hmac('sha256', "raza-pass:$meeting:$until", $config['livekit_api_secret']);
    return $until . '-' . substr($signature, 0, 20);
}

/** @return array<string, mixed>|null the answer of LiveKit's server, or null if it gave none */
function livekit(string $method, array $body, array $config): ?array
{
    if (!function_exists('curl_init')) {
        return null;
    }
    $now = time();
    $token = sign_jwt([
        'iss' => text($config, 'livekit_api_key'),
        'nbf' => $now - 60,
        'exp' => $now + 60,
        'video' => ['room' => $body['room'], 'roomAdmin' => true],
    ], text($config, 'livekit_api_secret'));
    $server = rtrim(preg_replace('/^ws/', 'http', text($config, 'livekit_url')), '/');
    $request = curl_init("$server/twirp/livekit.RoomService/$method");
    curl_setopt_array($request, [
        CURLOPT_POSTFIELDS => json_encode($body),
        CURLOPT_HTTPHEADER => ['Content-Type: application/json', "Authorization: Bearer $token"],
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CONNECTTIMEOUT => 4,
        CURLOPT_TIMEOUT => 6,
    ]);
    $answer = curl_exec($request);
    $status = curl_getinfo($request, CURLINFO_RESPONSE_CODE);
    $data = is_string($answer) ? json_decode($answer, true) : null;
    if ($status === 404 && is_array($data) && ($data['code'] ?? '') === 'not_found') {
        return []; // nobody has been in this meeting lately
    }
    return $status === 200 && is_array($data) ? $data : null;
}

/** @return list<array<string, mixed>>|null the people in the meeting, or null if that is unknown */
function people(string $meeting, array $config): ?array
{
    $found = livekit('ListParticipants', ['room' => $meeting], $config);
    return $found === null ? null : array_values(array_filter($found['participants'] ?? [], 'is_array'));
}

/** Sends everyone in the meeting a message about someone who wants to join. */
function tell_people(string $meeting, array $message, array $config): bool
{
    return livekit('SendData', [
        'room' => $meeting,
        'data' => base64_encode(json_encode($message, JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE)),
        'kind' => 'RELIABLE',
        'topic' => 'door',
    ], $config) !== null;
}

// The answer to someone who asks to join waits in a small temporary file until they ask again, a
// moment later.

const ANSWER_LASTS = 60;

function answer_file(string $meeting, string $identity, array $config): string
{
    $key = hash_hmac('sha256', "raza-answer:$meeting:$identity", $config['livekit_api_secret']);
    return sys_get_temp_dir() . "/raza-answer-$key";
}

function save_answer(string $meeting, string $identity, bool $ok, array $config): void
{
    if (file_put_contents(answer_file($meeting, $identity, $config), $ok ? 'yes' : 'no', LOCK_EX) === false) {
        respond(500, ['error' => 'server']);
    }
}

/** True for yes, false for no, and null while there is no answer. */
function read_answer(string $meeting, string $identity, array $config): ?bool
{
    $file = answer_file($meeting, $identity, $config);
    clearstatcache(true, $file);
    if (!is_file($file)) {
        return null;
    }
    $answer = file_get_contents($file);
    $old = time() - filemtime($file) > ANSWER_LASTS;
    if ($old || $answer === 'yes') {
        unlink($file); // a no stays for a while, so nobody can keep asking
    }
    return $old || $answer === '' ? null : $answer === 'yes';
}
