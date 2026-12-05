<?php
declare(strict_types=1);

$backupRoot = realpath('/Backup');
if ($backupRoot === false) {
    http_response_code(500);
    exit('Backup root niet beschikbaar.');
}

$rel = ltrim((string)($_GET['path'] ?? ''), '/');
if ($rel === '' || str_contains($rel, "\0")) {
    http_response_code(400);
    exit('Ongeldig pad.');
}

// Sta alleen paden toe binnen /Backup/<versie>/__changes/...
$fullPath = realpath($backupRoot . '/' . $rel);
if ($fullPath === false || !is_file($fullPath)) {
    http_response_code(404);
    exit('Bestand niet gevonden.');
}

$allowedPrefix = $backupRoot . DIRECTORY_SEPARATOR;
if (!str_starts_with($fullPath, $allowedPrefix)) {
    http_response_code(403);
    exit('Toegang geweigerd.');
}

$parts = explode(DIRECTORY_SEPARATOR, substr($fullPath, strlen($allowedPrefix)));
if (count($parts) < 3 || $parts[1] !== '__changes') {
    http_response_code(403);
    exit('Alleen bestanden uit __changes zijn downloadbaar.');
}

$filename = basename($fullPath);
$size = filesize($fullPath);

header('Content-Description: File Transfer');
header('Content-Type: application/octet-stream');
header('Content-Disposition: attachment; filename="' . rawurlencode($filename) . '"');
header('Content-Length: ' . (string)$size);
header('X-Content-Type-Options: nosniff');
readfile($fullPath);
exit;