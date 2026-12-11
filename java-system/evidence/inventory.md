# Инвентаризация системы

Система из лабораторной по СОП (`rabbitDemo`): REST-сервис книг публикует доменные события в RabbitMQ, сервис аудита их принимает и хранит журнал. Хранилище обоих сервисов — в памяти процесса, отдельной БД нет.

| Сервис | Порт | Зависимости | Переменные окружения | Проверка состояния |
|---|---|---|---|---|
| `demo-rest` (Spring Boot 4.0.3, Java 21; REST + GraphQL + publisher) | 8080 | RabbitMQ (exchange `books.events`), модули `books-api-contract`, `books-events-contract` | `SPRING_RABBITMQ_HOST`, `SPRING_RABBITMQ_USERNAME`, `SPRING_RABBITMQ_PASSWORD` | `GET /api` → 200 (actuator в сервисе нет) |
| `audit-service` (Spring Boot 4.0.3, Java 21; consumer) | 8081 | RabbitMQ (очередь аудита + DLQ), модуль `books-events-contract` | те же три | `GET /actuator/health` → `{"status":"UP"}`, включает состояние подключения к RabbitMQ |
| `rabbitmq` (`rabbitmq:4.3.6-management-alpine`) | 5672 (AMQP), 15672 (UI) | — | `RABBITMQ_DEFAULT_USER`, `RABBITMQ_DEFAULT_PASS` | `rabbitmq-diagnostics -q ping` |

По умолчанию в `application.*` прописано `localhost` и пользователь `guest`. В Docker это не работает: соседний контейнер — не localhost, а RabbitMQ пускает `guest` только с loopback. Поэтому адрес и учётные данные переопределяются переменными окружения при запуске.

## Сквозной сценарий

`scripts/e2e.sh <compose-файл>`:

1. `POST /api/authors` в `demo-rest` → HTTP 201.
2. `demo-rest` публикует `author.created` в RabbitMQ (лог: `Событие отправлено: author.created`).
3. `audit-service` получает событие (лог: `[AUDIT #N] author.created`), запись видна в `GET /api/audit`.

Скрипт печатает `RESULT: OK`, если автор с уникальным именем появился в журнале аудита.
