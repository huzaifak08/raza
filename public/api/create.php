<?php

declare(strict_types=1);

require __DIR__ . '/lib.php';

// Creates a meeting link. Needs the shared team password.

const MAX_FAILURES = 10;
const FAILURE_WINDOW = 15 * 60;

$body = read_post();
$config = require_config();
$hash = text($config, 'team_password_hash');
if ($hash === '') {
    respond(503, ['error' => 'not_configured']);
}

// Wrong guesses are counted per address in a small temporary file, since there is no database.
$key = hash_hmac('sha256', $_SERVER['REMOTE_ADDR'] ?? '', $config['livekit_api_secret']);
$file = fopen(sys_get_temp_dir() . "/raza-guesses-$key", 'c+');
if ($file === false || !flock($file, LOCK_EX)) {
    respond(500, ['error' => 'server']);
}
$since = time() - FAILURE_WINDOW;
$failures = array_filter(
    (array) json_decode((string) stream_get_contents($file), true),
    static fn($time) => is_int($time) && $time > $since,
);
if (count($failures) >= MAX_FAILURES) {
    respond(429, ['error' => 'too_many_attempts']);
}

$correct = password_verify(text($body, 'password'), $hash);
$failures = $correct ? [] : [...$failures, time()];
rewind($file);
ftruncate($file, 0);
fwrite($file, json_encode(array_values($failures)));
fclose($file);

if (!$correct) {
    respond(403, ['error' => 'wrong_password']);
}
respond(200, ['meeting' => new_meeting($config)]);
