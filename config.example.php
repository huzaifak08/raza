<?php

// Copy to config.php on the server, OUTSIDE the public web folder, and fill in there.
// Never commit the real config.php.
return [
    'livekit_url' => 'wss://your-project.livekit.cloud',
    'livekit_api_key' => '',
    'livekit_api_secret' => '',
    'team_password_hash' => '', // output of PHP password_hash()
    'mail_from' => 'raza@example.com', // sends the invites; an email account on your own domain
];
