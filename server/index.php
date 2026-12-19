<?php
header('Content-Type: application/json');
$token = '14b50bc18c2b2da6447fb22ead16ac2a';
$auth = $_SERVER['HTTP_AUTHORIZATION'] ?? '';
if ($auth !== 'Bearer '.$token) { http_response_code(401); echo json_encode(['error'=>'unauthorized']); exit; }
$file = __DIR__.'/cookies.json';
$req = __DIR__.'/refresh.flag';
$path = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH);
if ($_SERVER['REQUEST_METHOD']==='POST') {
  file_put_contents($file, file_get_contents('php://input'));
  @unlink($req);
  echo json_encode(['ok'=>true]);
} elseif (strpos($path,'request')!==false) {
  echo json_encode(['refresh'=>file_exists($req)]);
} elseif (strpos($path,'refresh')!==false) {
  file_put_contents($req,'1');
  echo json_encode(['ok'=>true,'message'=>'fresh cookie requested']);
} else {
  echo file_exists($file) ? file_get_contents($file) : json_encode(['cookies'=>[]]);
}
