#!/usr/bin/env bash
# Задание 5: эксперимент по отказу одного сервиса.
set -u
cd "$(dirname "$0")/.."
export NO_PROXY='*' no_proxy='*'
ps_(){ docker compose ps --format 'table {{.Service}}\t{{.Status}}'; }
post(){ curl -s -o /dev/null -w "POST /api/authors -> HTTP %{http_code} за %{time_total}s\n" -X POST -H 'Content-Type: application/json' -d "{\"firstName\":\"$1\",\"lastName\":\"Fail\"}" http://localhost:8080/api/authors; }
audit_count(){ docker compose exec -T audit-service wget -qO- 'http://localhost:8081/api/audit?limit=1' | grep -o '"totalEntries":[0-9]*'; }

echo "===== Исходное состояние"; ps_; audit_count

echo; echo "===== Отказ 1: остановлен audit-service"
docker compose stop audit-service >/dev/null 2>&1; ps_
post during-audit-down-1; post during-audit-down-2
echo "\$ очередь q.audit.events в RabbitMQ:"; docker compose exec -T rabbitmq rabbitmqctl -q list_queues name messages | grep audit
docker compose start audit-service >/dev/null 2>&1
s=$(date +%s); until [ "$(docker inspect -f '{{.State.Health.Status}}' books-audit-service-1)" = healthy ]; do sleep 1; done; echo "audit-service снова healthy через $(( $(date +%s)-s )) s"
sleep 2; audit_count; docker compose logs --no-log-prefix audit-service 2>&1 | grep -E "AUDIT #.*during-audit-down" | tail -2
echo "\$ очередь после восстановления:"; docker compose exec -T rabbitmq rabbitmqctl -q list_queues name messages | grep audit

echo; echo "===== Отказ 2: остановлен rabbitmq"
docker compose stop rabbitmq >/dev/null 2>&1
post during-rabbit-down
docker compose logs --no-log-prefix demo-rest 2>&1 | grep "Не удалось отправить" | tail -1
echo "ждём, пока healthcheck audit-service заметит отказ брокера..."; s=$(date +%s); until [ "$(docker inspect -f '{{.State.Health.Status}}' books-audit-service-1)" = unhealthy ] || [ $(( $(date +%s)-s )) -gt 90 ]; do sleep 2; done
ps_; echo "\$ GET /actuator/health (audit-service)"; docker compose exec -T audit-service wget -qO- http://localhost:8081/actuator/health 2>&1 | head -c 300; echo
docker compose start rabbitmq >/dev/null 2>&1
s=$(date +%s); until [ "$(docker inspect -f '{{.State.Health.Status}}' books-audit-service-1)" = healthy ] && [ "$(docker inspect -f '{{.State.Health.Status}}' books-rabbitmq-1)" = healthy ]; do sleep 1; [ $(( $(date +%s)-s )) -gt 180 ] && break; done; echo "система снова healthy через $(( $(date +%s)-s )) s"; ps_
post after-rabbit-up; sleep 2; audit_count
docker compose logs --no-log-prefix audit-service 2>&1 | grep -E "AUDIT #" | tail -2
