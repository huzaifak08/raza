<?php

declare(strict_types=1);

require __DIR__ . '/lib.php';

// Someone in the meeting lets a person in who asked to join (join.php), or declines. Everyone in a
// meeting has a pass for it, so a pass shows that they may decide.

$body = read_post();
$config = require_config();

$meeting = text($body, 'meeting');
$id = text($body, 'id');
if (!is_meeting($meeting, $config) || !is_pass(text($body, 'pass'), $meeting, $config)) {
    respond(403, ['error' => 'no_pass']);
}
if (preg_match('/^[0-9a-f]{20}$/D', $id) !== 1 || !is_bool($body['ok'] ?? null)) {
    respond(400, ['error' => 'bad_request']);
}

save_answer($meeting, $id, $body['ok'], $config);
// So that the question goes away for the others.
tell_people($meeting, ['id' => $id, 'done' => true], $config);
respond(200, ['ok' => true]);
