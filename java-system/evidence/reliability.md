# Задание 5. Надёжный запуск системы

Файл: `compose.yaml`. Запуск с нуля одной командой:

```
cp .env.example .env      # и задать свой пароль
docker compose up -d --build
```

Сырой вывод: `logs/failure-test.txt`, `logs/volume-recreate.txt`, `logs/opt-measure.txt`, `logs/opt-e2e.txt`.

## Как выполнены требования

| Требование | Как сделано | Проверка |
|---|---|---|
| Общение по именам, наружу только входной сервис | Сети `frontend` (только `demo-rest`) и `backend` (все три). `ports` есть только у `demo-rest`, и только на `127.0.0.1` | `getent hosts rabbitmq audit-service` из `demo-rest` → `172.22.0.2 rabbitmq`, `172.22.0.3 audit-service`; с хоста `curl localhost:8081` и `localhost:15672` → `000` (соединения нет) |
| Порядок старта по готовности | `depends_on: rabbitmq: condition: service_healthy` у обоих сервисов, без `sleep` | сервисы стартуют только после `rabbitmq (healthy)` |
| Проверка состояния средствами Docker | `HEALTHCHECK` в обоих Dockerfile, `healthcheck` у RabbitMQ в Compose | `docker compose ps` → `(healthy)` у всех трёх |
| Конфигурация при запуске | адрес брокера и учётные данные — через `environment`, значения из `.env` | в образе их нет (`security.md`) |
| Файл секретов не в репозитории | `.env` в `.gitignore`, в Git — `.env.example` | `git check-ignore -v .env` |
| Данные вне контейнера | named volume `rabbitmq-data` → `/var/lib/rabbitmq`, `hostname: rabbitmq` | сообщение в очереди пережило `docker compose down` / `up` |

### Проверки состояния

| Сервис | Команда | Что значит «здоров» |
|---|---|---|
| `rabbitmq` | `rabbitmq-diagnostics -q ping` | узел RabbitMQ запущен и отвечает |
| `demo-rest` | `java -cp /hc HealthCheck http://localhost:8080/api` | HTTP 2xx/3xx от корня REST API, то есть Tomcat и контекст Spring подняты |
| `audit-service` | `java -cp /hc HealthCheck http://localhost:8081/actuator/health` | Spring Actuator отвечает `UP`, а в его состав входит проверка подключения к RabbitMQ |

`HealthCheck` — маленький класс на `java.net.http.HttpClient`, компилируется в стадии `build`. Он нужен, потому что проверка не должна зависеть от `curl`/`wget` в образе: тот же Dockerfile работает и с базовыми образами без shell (задание 6).

`start_period: 60s` даёт JVM время на запуск: неудачные проверки в этот период не считаются. `interval: 10s`, `retries: 5` — сервис признаётся `unhealthy` после ~50 s подряд неудачных проверок.

### Почему `hostname: rabbitmq`

RabbitMQ хранит данные в каталоге, имя которого содержит имя узла `rabbit@<hostname>`. По умолчанию hostname контейнера — его случайный ID, он меняется при каждом пересоздании, и новый узел не увидел бы старые данные в том же volume. Фиксированный hostname делает volume полезным.

## Сквозной сценарий

```
$ docker compose up -d     → все healthy за 13.4–14.7 s
$ scripts/e2e.sh compose.yaml
HTTP 201
[AUDIT #1] author.created | Создан автор «E2E-045806 Test» (национальность: RU)
RESULT: OK
```

`audit-service` не опубликован, поэтому скрипт читает его журнал изнутри сети: `docker compose exec audit-service wget -qO- http://localhost:8081/api/audit`.

## Эксперимент по отказу

### Отказ 1: остановлен `audit-service`

```
$ docker compose stop audit-service
POST /api/authors -> HTTP 201 за 0.214s
POST /api/authors -> HTTP 201 за 0.218s
$ rabbitmqctl list_queues name messages
q.audit.events      2          ← события ждут в очереди
q.audit.events.dlq  0
$ docker compose start audit-service
audit-service снова healthy через 7 s
[AUDIT #1] author.created | Создан автор «during-audit-down-1 Fail»
[AUDIT #2] author.created | Создан автор «during-audit-down-2 Fail»
q.audit.events      0          ← очередь разобрана
```

**Поведение:** деградация без потерь. `demo-rest` продолжает работать с той же скоростью, пользователь ничего не замечает. Брокер копит события в durable-очереди; после возврата аудит забирает их в исходном порядке.

**Цена:** журнал аудита хранится в памяти процесса (так устроен сервис в проекте СОП), поэтому после перезапуска счётчик начался заново (`totalEntries` 300 → 2). Записи, которые были до остановки, потеряны. Для настоящей системы журнал нужно хранить в БД с собственным volume.

### Отказ 2: остановлен `rabbitmq`

```
$ docker compose stop rabbitmq
POST /api/authors -> HTTP 201 за 5.216s        ← ответ успешный, но в 25 раз медленнее
demo-rest ERROR: Не удалось отправить событие author.created: java.net.UnknownHostException: rabbitmq: Try again
audit-service   Up (unhealthy)
$ GET /actuator/health (audit-service) → HTTP 503
```

**Поведение:**

- `demo-rest` — **таймаут и тихая потеря данных.** Автор создан (201), но отправка события висела 5 s на попытке найти брокер и завершилась ошибкой, которую код только пишет в лог. Событие `during-rabbit-down` в аудит так и не попало. Healthcheck `demo-rest` остаётся `healthy`: он проверяет только REST API, а не связь с брокером.
- `audit-service` — **честная ошибка.** Actuator включает проверку RabbitMQ, отвечает 503, Docker помечает контейнер `unhealthy`.

**Восстановление:**

```
$ docker compose start rabbitmq
система снова healthy через 15 s
POST /api/authors -> HTTP 201 за 0.216s
[AUDIT #3] author.created | Создан автор «after-rabbit-up Fail»
```

Spring AMQP сам переподключился у обоих сервисов, вмешательства не понадобилось.

**Вывод:** самое слабое место — синхронная отправка события без outbox и повторов. Исправлять надо в коде: сохранять событие вместе с изменением (transactional outbox) и отправлять позже; healthcheck `demo-rest` стоит дополнить проверкой брокера, хотя бы как readiness.

### Данные переживают пересоздание контейнеров

```
$ docker compose stop audit-service
POST -> HTTP 201                          ← событие осталось в очереди
q.audit.events  1
$ docker compose down                     ← контейнеры и сети удалены, volume нет
$ docker volume ls | grep books
local     books_rabbitmq-data
$ docker compose up -d                    → все healthy за 13.4 s
журнал audit-service: «Создан автор «survive-recreate Volume»»
```

Сообщение было записано в volume брокера, пережило удаление всех контейнеров и было доставлено новому `audit-service`.

## Проверка состояния Docker и пробы оркестратора

| | `HEALTHCHECK` Docker / Compose | Пробы Kubernetes |
|---|---|---|
| Сколько видов | один | три: `startupProbe`, `readinessProbe`, `livenessProbe` |
| Что происходит при `unhealthy` | только меняется статус. Docker **не перезапускает** и **не убирает трафик**; `restart: unless-stopped` срабатывает, только если процесс упал | liveness — контейнер перезапускается; readiness — pod убирается из Service и не получает трафик, но не перезапускается; startup — остальные пробы ждут, пока приложение стартует |
| Кто использует результат | `depends_on: condition: service_healthy` при старте; человек в `docker compose ps` | kubelet и балансировщик постоянно, всю жизнь pod |
| Где выполняется | команда внутри контейнера (нужен бинарник в образе) | kubelet сам делает HTTP/TCP/gRPC-запрос снаружи контейнера, или `exec` внутри |

Отсюда два практических следствия. В Kubernetes `HEALTHCHECK` из Dockerfile игнорируется, и класс `HealthCheck` можно не тащить в образ — kubelet сделает HTTP-запрос сам. А разделение readiness/liveness решает проблему из отказа 2: проверку брокера логично сделать readiness-пробой (без брокера не принимать запросы), а не liveness (перезапуск `demo-rest` брокер не починит).
