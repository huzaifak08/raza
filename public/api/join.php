<?php

declare(strict_types=1);

require __DIR__ . '/lib.php';

// Gives someone with a valid meeting link a short-lived LiveKit pass for that meeting only.

const MAX_PEOPLE = 3;

$body = read_post();
$config = require_config();

$meeting = text($body, 'meeting');
if (!is_meeting($meeting, $config)) {
    respond(404, ['error' => 'unknown_meeting']);
}

$name = text($body, 'name');
if (preg_match('/^[^\p{Cc}]{1,40}$/uD', $name) !== 1) {
    respond(400, ['error' => 'bad_name']);
}

// The browser tab's private ID. Rejoining from the same tab replaces the old connection instead of
// taking a second place. It is hashed because everyone in a meeting can see identities.
$tab = text($body, 'tab');
if (preg_match('/^[0-9a-f-]{36}$/D', $tab) !== 1) {
    respond(400, ['error' => 'bad_request']);
}
$identity = substr(hash_hmac('sha256', "raza-tab:$tab", $config['livekit_api_secret']), 0, 20);

$now = time();
respond(200, [
    'url' => text($config, 'livekit_url'),
    'token' => sign_jwt([
        'iss' => text($config, 'livekit_api_key'),
        'sub' => $identity,
        'name' => $name,
        'nbf' => $now - 60,
        'exp' => $now + 600, // only for connecting; LiveKit renews it during the call
        'video' => [
            'room' => $meeting,
            'roomJoin' => true,
            'canPublish' => true,
            'canSubscribe' => true,
            'canPublishData' => true,
            'canUpdateOwnMetadata' => true, // cursor colour and the presenter's cursor switch
        ],
        'roomConfig' => ['maxParticipants' => MAX_PEOPLE, 'emptyTimeout' => 300, 'departureTimeout' => 20],
    ], text($config, 'livekit_api_secret')),
]);
