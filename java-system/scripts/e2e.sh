#!/usr/bin/env bash
# Сквозной сценарий: создать автора в demo-rest -> событие через RabbitMQ -> запись в audit-service.
# Использование: scripts/e2e.sh <compose-файл>
set -u
export NO_PROXY='*' no_proxy='*'
F=${1:-compose.yaml}
NAME="E2E-$(date +%H%M%S)"
echo "\$ curl -X POST http://localhost:8080/api/authors  {firstName: $NAME}"
curl -s -o /tmp/e2e-post.json -w "HTTP %{http_code}\n" -X POST -H 'Content-Type: application/json' \
  -d "{\"firstName\":\"$NAME\",\"lastName\":\"Test\",\"nationality\":\"RU\"}" http://localhost:8080/api/authors
sleep 2
# audit-service может быть не опубликован наружу — тогда читаем журнал изнутри сети
audit(){ curl -sf "http://localhost:8081/api/audit?limit=$1" 2>/dev/null || docker compose -f "$F" exec -T audit-service wget -qO- "http://localhost:8081/api/audit?limit=$1"; }
echo "\$ GET http://audit-service:8081/api/audit?limit=3"
audit 3; echo
echo "\$ docker compose logs demo-rest | grep 'Событие отправлено' | tail -1"
docker compose -f "$F" logs --no-log-prefix demo-rest 2>&1 | grep 'Событие отправлено' | tail -1
echo "\$ docker compose logs audit-service | grep AUDIT | tail -1"
docker compose -f "$F" logs --no-log-prefix audit-service 2>&1 | grep 'AUDIT #' | tail -1
if audit 50 | grep -q "$NAME"; then echo "RESULT: OK — событие $NAME дошло до audit-service"; else echo "RESULT: FAIL"; fi
