<?php

declare(strict_types=1);

require __DIR__ . '/lib.php';

// Emails the meeting link to people. Needs a valid meeting link, not the team password.
// Only the inviter's name comes from the visitor. The wording and the site address are fixed,
// and there is a daily limit, so this cannot be used to send other mail.

const SITE = 'https://raza.huzaifakhan.com';
const MAX_ADDRESSES = 5;
const MAX_PER_DAY = 40;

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
$emails = is_array($body['emails'] ?? null) ? $body['emails'] : [];
foreach ($emails as $email) {
    if (!is_string($email) || filter_var($email, FILTER_VALIDATE_EMAIL) === false) {
        respond(400, ['error' => 'bad_email']);
    }
}
$emails = array_values(array_unique($emails));
if ($emails === [] || count($emails) > MAX_ADDRESSES) {
    respond(400, ['error' => 'bad_email_count']);
}
$from = mail_from($config);
if ($from === '') {
    respond(503, ['error' => 'email_not_set_up']);
}

[$file, $times] = open_times('invites', $config, 24 * 60 * 60);
if (count($times) + count($emails) > MAX_PER_DAY) {
    respond(429, ['error' => 'too_many_invites']);
}
save_times($file, [...$times, ...array_fill(0, count($emails), time())]);

$link = SITE . "/m/$meeting";
// Only someone in the meeting can give others a pass, so that they can come in without asking. It is
// behind a #, so that it does not end up in the server's logs.
if (is_pass(text($body, 'pass'), $meeting, $config)) {
    $link .= '#' . new_pass($meeting, 0, $config);
}
$safeName = htmlspecialchars($name, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
$plain = "$name invited you to a meeting on Raza.\r\n\r\nJoin here:\r\n$link\r\n\r\n"
    . "Open the link in your browser and enter your name. You do not need an account.\r\n";
$html = <<<HTML
    <!doctype html>
    <html lang="en"><body style="margin:0;padding:32px 16px;background:#f4f2f7;font-family:Arial,sans-serif;color:#1a1821">
    <div style="max-width:440px;margin:0 auto;padding:32px;background:#ffffff;border-radius:16px">
    <p style="margin:0 0 20px;font-size:18px;font-weight:bold">Raza</p>
    <p style="margin:0 0 24px;font-size:16px;line-height:1.5"><b>$safeName</b> invited you to a meeting.</p>
    <p style="margin:0 0 24px"><a href="$link" style="display:inline-block;padding:14px 28px;background:#f25d0d;border-radius:28px;color:#190e08;font-weight:bold;text-decoration:none">Join meeting</a></p>
    <p style="margin:0 0 16px;font-size:14px;line-height:1.5;color:#55525e">Open the link in your browser and enter your name. You do not need an account.</p>
    <p style="margin:0;font-size:12px;line-height:1.5;word-break:break-all"><a href="$link" style="color:#55525e">$link</a></p>
    </div></body></html>
    HTML;

$boundary = 'raza-' . bin2hex(random_bytes(12));
$message = '';
foreach (['text/plain' => $plain, 'text/html' => $html] as $type => $content) {
    $message .= "--$boundary\r\nContent-Type: $type; charset=UTF-8\r\n"
        . "Content-Transfer-Encoding: base64\r\n\r\n" . chunk_split(base64_encode($content)) . "\r\n";
}
$message .= "--$boundary--\r\n";
$headers = [
    'From' => "Raza <$from>",
    'MIME-Version' => '1.0',
    'Content-Type' => "multipart/alternative; boundary=\"$boundary\"",
];
$subject = mb_encode_mimeheader("$name invited you to a meeting", 'UTF-8', 'B');

// One message each, so people do not see each other's addresses.
$failed = [];
foreach ($emails as $email) {
    if (!mail($email, $subject, $message, $headers, "-f$from")) {
        $failed[] = $email;
    }
}
respond(200, ['failed' => $failed]);
