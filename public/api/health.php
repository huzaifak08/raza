<?php

declare(strict_types=1);

require __DIR__ . '/lib.php';

// Reports whether the server config is usable. Only ever outputs true or false, never a value.

$config = load_config();
$settings = $config ?? [];
$url = text($settings, 'livekit_url');

$livekit = preg_match('#^wss://[a-z0-9-]+(\.[a-z0-9-]+)*\.livekit\.cloud/?$#', $url) === 1
    && $url !== 'wss://your-project.livekit.cloud'
    && text($settings, 'livekit_api_key') !== ''
    && text($settings, 'livekit_api_secret') !== '';

respond(200, [
    'ok' => true,
    'config' => $config !== null,
    'config_private' => $config !== null && (fileperms(config_path()) & 0077) === 0,
    'livekit' => $livekit,
    // Whether this server can ask LiveKit who is in a meeting.
    'livekit_answers' => $livekit && people('health', $settings) !== null,
    'team_password' => password_get_info(text($settings, 'team_password_hash'))['algo'] !== null,
    'email' => mail_from($settings) !== '',
]);
