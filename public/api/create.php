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

// Wrong guesses are counted per address.
[$file, $failures] = open_times($_SERVER['REMOTE_ADDR'] ?? '', $config, FAILURE_WINDOW);
if (count($failures) >= MAX_FAILURES) {
    respond(429, ['error' => 'too_many_attempts']);
}

$correct = password_verify(text($body, 'password'), $hash);
save_times($file, $correct ? [] : [...$failures, time()]);

if (!$correct) {
    respond(403, ['error' => 'wrong_password']);
}
$meeting = new_meeting($config);
// Whoever makes a meeting never has to ask to join it.
respond(200, ['meeting' => $meeting, 'pass' => new_pass($meeting, 0, $config)]);
