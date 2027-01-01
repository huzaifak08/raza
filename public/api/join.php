<?php

declare(strict_types=1);

require __DIR__ . '/lib.php';

// Gives someone with a valid meeting link a short-lived LiveKit token for that meeting only.
// Someone without a pass (from an email invite, from making the meeting, or from being in it before)
// first has to be let in by the people in the meeting. They ask again every few seconds.

const MAX_PEOPLE = 3;
/** How long someone who was let in can come back without asking. */
const PASS_LASTS = 12 * 60 * 60;
/** Windows apps up to 1.0.82 cannot wait. Make this false once nobody uses those any more. */
const OLD_APPS_MAY_JOIN = true;

$body = read_post();
$config = require_config();

$meeting = text($body, 'meeting');
if (!is_meeting($meeting, $config)) {
    respond(404, ['error' => 'unknown_meeting']);
}

$name = text($body, 'name');
if (!is_name($name)) {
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
$pass = null;
if (!is_pass(text($body, 'pass'), $meeting, $config)) {
    if (($body['waits'] ?? false) === true) {
        wait_for_answer($meeting, $identity, $name, $config);
        $pass = new_pass($meeting, $now + PASS_LASTS, $config);
    } elseif (!OLD_APPS_MAY_JOIN) {
        respond(403, ['error' => 'update_app']);
    }
}

respond(200, [
    'pass' => $pass, // a new one, if they had none
    'url' => text($config, 'livekit_url'),
    'token' => sign_jwt([
        'iss' => text($config, 'livekit_api_key'),
        'sub' => $identity,
        'name' => $name,
        // Shows that this app can let others in.
        'attributes' => ($body['waits'] ?? false) === true ? ['door' => 'yes'] : new stdClass(),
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

/** Returns if this person may come in now. Otherwise asks the people in the meeting, and ends the request. */
function wait_for_answer(string $meeting, string $identity, string $name, array $config): void
{
    $people = people($meeting, $config) ?? people($meeting, $config);
    if ($people === null) {
        respond(503, ['error' => 'livekit_silent']);
    }
    // The first one comes in directly, and so does someone who refreshed the page.
    if ($people === [] || in_array($identity, array_column($people, 'identity'), true)) {
        return;
    }
    // Nobody is there who could answer: only old apps.
    if (array_filter($people, static fn($p) => ($p['attributes']['door'] ?? '') === 'yes') === []) {
        return;
    }
    $answer = read_answer($meeting, $identity, $config);
    if ($answer === true) {
        return;
    }
    if ($answer === false) {
        respond(403, ['error' => 'declined']);
    }
    if (count($people) >= MAX_PEOPLE) {
        respond(409, ['error' => 'full']);
    }
    if (!tell_people($meeting, ['id' => $identity, 'name' => $name], $config)) {
        respond(503, ['error' => 'livekit_silent']);
    }
    respond(200, ['waiting' => true]);
}
