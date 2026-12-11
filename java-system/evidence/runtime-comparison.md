# Задание 6. Выбор runtime-образа

Файл: `docker/runtime/Dockerfile` — один артефакт (стадия `build` из `books/<сервис>-build`), четыре варианта итоговой стадии (`--target`).
Скрипты: `scripts/runtime-compare.sh`, `scripts/trivy-scan.sh`.
Сырой вывод: `logs/runtime/compare-*.txt`, `logs/runtime/trivy.txt`, `logs/runtime/process-users.txt`, `logs/runtime/build-*.txt`, `logs/runtime/distroless-diagnostics.txt`.

| Вариант | Базовый образ | Что внутри |
|---|---|---|
| A. alpine | `eclipse-temurin:21-jre-alpine` | Alpine (musl), JRE 21 целиком, shell, apk |
| B. ubuntu | `eclipse-temurin:21-jre` | Ubuntu (glibc), JRE 21 целиком, bash, apt |
| C. distroless | `gcr.io/distroless/java21-debian12:nonroot` | glibc, JRE 21, сертификаты, tzdata; **нет shell и пакетного менеджера** |
| D. jlink (повышенный уровень) | `alpine:3.20` + своя JRE | Alpine, shell, JRE только из нужных модулей (72 MB) |

## Методика

- Один и тот же jar и слои Spring Boot во всех вариантах, отличается только итоговая стадия.
- Каждый вариант запускался одинаково: `docker run --read-only --tmpfs /tmp --memory 256m`, в сети `books_backend` с работающим RabbitMQ.
- Время до первого ответа — от `docker run` до первого HTTP 200 на `/api` (`demo-rest`) или `/actuator/health` (`audit-service`), опрос каждые 0.2 s.
- Память в покое — `docker stats --no-stream` через 20 s после первого ответа.
- Пакеты: `apk info | wc -l`, `dpkg -l | grep -c ^ii`; в distroless нет ни shell, ни dpkg, поэтому пакеты посчитаны снаружи — по файлам `var/lib/dpkg/status.d/` в `docker export`.
- Уязвимости — Trivy 0.58.1, отдельно для OS-пакетов и для jar-файлов приложения.
- Совместимость с healthcheck — запуск `HealthCheck` в exec-форме, как в `HEALTHCHECK CMD [...]`.

## Результаты: demo-rest

| | A. alpine | B. ubuntu | C. distroless | D. jlink |
|---|---|---|---|---|
| Размер (DISK USAGE) | 454 MB | 615 MB | 420 MB | **296 MB** |
| Размер (CONTENT SIZE) | 152 MB | 191 MB | 138 MB | **129 MB** |
| Число слоёв | 12 | 13 | 36 | **9** |
| `docker run` → первый 200 | 3.8 s | 3.7 s | 3.8 s | 3.8 s |
| Память в покое (лимит 256 MiB) | 225.8 MiB | 233.5 MiB | 232.6 MiB | 227.5 MiB |
| Shell, `docker exec … sh` | есть | есть | **нет** (`exec: "sh": executable file not found`) | есть |
| Пользователь процесса | uid 100 `app` | uid 999 `app` | uid 65532 `nonroot` | uid 100 `app` |
| Как проверить пользователя | `docker exec … id` | `docker exec … id` | только снаружи: `docker top`, `docker inspect -f '{{.Config.User}}'` | `docker exec … id` |
| Пакеты ОС | 73 | 140 | 41 | **14** |
| CVE в ОС (Trivy) | 38 (0 crit, 12 high) | 154 (0 crit, 4 high) | 128 (2 crit, 17 high) | **2** (0 crit, 2 high) |
| CVE в jar приложения | 110 (11 crit) | 110 (11 crit) | 110 (11 crit) | 110 (11 crit) |
| Healthcheck в exec-форме | работает | работает | работает (`/usr/bin/java`) | работает |
| Healthcheck в shell-форме (`CMD-SHELL`, `--health-cmd`) | работает | работает | **не работает**: нет `/bin/sh` | работает |

## Проверка на сервисе другой природы: audit-service

`audit-service` — consumer сообщений с Actuator, без GraphQL и OpenAPI, зависимостей в 3 раза меньше.

| | A. alpine | B. ubuntu | C. distroless | D. jlink |
|---|---|---|---|---|
| Размер (DISK USAGE) | 351 MB | 513 MB | 317 MB | **194 MB** |
| `docker run` → первый 200 | 2.5 s | 2.5 s | 2.5 s | 3.1 s |
| Память в покое | 153.4 MiB | 161.9 MiB | 165.2 MiB | 156.9 MiB |
| Пакеты ОС / CVE в ОС | 73 / 38 | 140 / 154 | 41 / 128 | **14 / 2** |
| CVE в jar | 101 | 101 | 101 | 101 |

Вывод подтвердился: порядок по размеру и числу пакетов тот же, время запуска и память почти не зависят от базового образа.

## Что показали цифры

1. **Время запуска и память определяет JVM, а не ОС.** Разница между вариантами — 0.1–0.6 s и до 16 MiB, в пределах шума.
2. **Размер.** jlink выигрывает больше всех: JRE на 72 MB вместо ~165 MB. distroless меньше alpine лишь на 34 MB: JRE в нём полная.
3. **Слои.** У distroless 36 слоёв: Google собирает базовый образ из множества мелких. Скачивается он при этом не дольше — CONTENT SIZE меньше, чем у alpine.
4. **Уязвимости.** Число пакетов не равно числу CVE. distroless на Debian 12 содержит 41 пакет, но 128 CVE, включая 2 критических, — пакеты Debian обновляются медленнее. Alpine 3.24 — 73 пакета и 38 CVE. Меньше всего у jlink на голом Alpine: 2 CVE.
5. **Главный источник уязвимостей — не ОС, а зависимости приложения:** 110 CVE в jar, из них 11 критических (jackson, amqp-client, guava, netty), и их не убирает ни один базовый образ. Их лечит обновление Spring Boot и библиотек. Для сравнения, наивный образ: 1014 CVE в ОС и 352 в jar (Maven и `.m2` тоже сканируются).

## Урезанная JRE (jlink): как определён набор модулей

```dockerfile
RUN jdeps --ignore-missing-deps --multi-release 21 -q --print-module-deps \
      --class-path 'dependencies/lib/*:snapshot-dependencies/lib/*' \
      application/app.jar /hc/HealthCheck.class > /modules.txt \
 && jlink --add-modules "$(cat /modules.txt),jdk.crypto.ec,jdk.localedata,jdk.management.agent" \
      --strip-debug --no-man-pages --no-header-files --compress=zip-6 --output /jre
```

1. `jdeps` анализирует байткод приложения и всех библиотек и печатает модули JDK, на которые есть ссылки. Для `demo-rest`:
   `java.base, java.compiler, java.desktop, java.instrument, java.naming, java.net.http, java.prefs, java.scripting, java.security.jgss, java.security.sasl, java.sql, jdk.jfr, jdk.management, jdk.unsupported`.
2. Добавлены модули, которые `jdeps` не видит, потому что их используют через рефлексию или `ServiceLoader`: `jdk.crypto.ec` (TLS с ECDSA-сертификатами), `jdk.localedata` (локали, кроме английской), `jdk.management.agent` (JMX).
3. `--strip-debug --compress=zip-6` убирают отладочную информацию и сжимают модули: 72 MB против ~165 MB полной JRE.
4. Проверка — сервис запускается, проходит сквозной сценарий и healthcheck. Если модуля не хватает, приложение падает с `ClassNotFoundException` / `NoClassDefFoundError` при первом обращении — поэтому такой образ обязательно прогонять полным набором тестов.

## Диагностика сбоя в образе без shell

Поломка: `demo-rest` в distroless запущен с опечаткой `SPRING_RABBITMQ_HOST=rabbit-mq` (`logs/runtime/distroless-diagnostics.txt`).

**Симптом.** Сервис поднялся и отвечает, но:

```
POST /api/authors -> HTTP 201, 4.33s          ← создание в 20 раз медленнее обычного
событие Broken в аудите: 0                    ← событие потерялось
```

**Шаг 0.** Зайти внутрь нельзя:

```
$ docker exec broken sh
OCI runtime exec failed: exec: "sh": executable file not found in $PATH
```

**Шаг 1. Логи** — всё, что приложение пишет в stdout, доступно без shell:

```
$ docker logs broken | grep "Не удалось"
ERROR ... AuthorEventPublisher : Не удалось отправить событие author.created: java.net.UnknownHostException: rabbit-mq: No address associated with hostname
```

**Шаг 2. Конфигурация — снаружи**, через Docker API:

```
$ docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' broken | grep RABBITMQ_HOST
SPRING_RABBITMQ_HOST=rabbit-mq
```

**Шаг 3. Отладочный контейнер в пространствах имён сломанного.** Свои инструменты приносим с собой: busybox с shell подключается к сети (`--network container:`) и процессам (`--pid container:`) сломанного контейнера, не меняя его образ:

```
$ docker run --rm --network container:broken --pid container:broken busybox:1.36 sh -c '...'
# DNS из сети контейнера:
nslookup rabbit-mq    → нет ответа за 5 s (Terminated)
nslookup rabbitmq     → Name: rabbitmq  Address: 172.23.0.2
# порт брокера по правильному имени:
rabbitmq (172.23.0.2:5672) open
```

Прочитать `/proc/1/environ` процесса java из отладочного контейнера не вышло (`Permission denied` — и от root, и от того же uid 65532): ядро не даёт читать окружение чужого процесса без прав ptrace между контейнерами. Для этой проверки хватило `docker inspect`.

**Причина.** Процесс получил адрес `rabbit-mq`; такого имени в сети `books_backend` нет, сервис брокера называется `rabbitmq`.

**Исправление и проверка:**

```
SPRING_RABBITMQ_HOST=rabbitmq
POST /api/authors -> HTTP 201, 0.32s
событие Fixed в аудите: 1
```

Тот же приём (`docker debug` в Docker Desktop, `kubectl debug --target` в Kubernetes) — основной способ разбираться с образами без shell.

## Письменные ответы

**Почему для Java-сервиса нельзя использовать пустой базовый образ так же, как для Go-бинарника?**
Go собирается в один статический бинарник, которому ничего не нужно, кроме ядра. Java-приложение — это байткод, ему нужна JVM: бинарник `java`, его разделяемые библиотеки (`libjvm.so`), libc (glibc или musl), модули JDK, плюс сертификаты и tzdata. В `scratch` ничего этого нет. Ближайшее к `scratch` для Java — distroless (только JRE и libc) или своя jlink-JRE на минимальном образе. Исключение — нативная компиляция GraalVM `native-image`, но для Spring с рефлексией и GraphQL это отдельный большой проект.

**Что потеряли и что приобрели при переходе на образ без shell?**
Приобрели: атакующий, получивший выполнение кода в JVM, не найдёт `sh`, `wget`, `apk` — не сможет запустить скрипт или докачать инструменты; 41 пакет вместо 73–140; пользователь `nonroot` уже создан, Dockerfile проще. Потеряли: `docker exec … sh`, `id`, `ls`, `cat` — интерактивную отладку; healthcheck в shell-форме и `--health-cmd` (только exec-форма); привычные утилиты в healthcheck (`curl`, `wget`) — пришлось писать свой `HealthCheck` на Java. При этом distroless на Debian 12 по CVE оказался хуже Alpine: 128 против 38.

**Как диагностировать сбой в production-контейнере без shell?**
По порядку: `docker logs` и централизованный сбор логов; `docker inspect` — окружение, сеть, состояние, код выхода, `OOMKilled`; метрики и health-эндпоинты приложения (Actuator) извне; отладочный контейнер с инструментами в пространствах имён сломанного (`docker run --network container:X --pid container:X`, `docker debug`, `kubectl debug`). Для JVM — JFR и JMX, включённые заранее через `JAVA_TOOL_OPTIONS`.

**Какой вариант для production, а какой для отладки?**
- **Production — D. jlink на Alpine:** самый маленький (296 / 194 MB, −35% и −45% к alpine), меньше всего пакетов ОС (14) и CVE ОС (2), при этом shell есть, и в аварийной ситуации можно зайти внутрь. Время запуска и память те же, что у остальных. Риск — сборка требует поддержки списка модулей: после обновления библиотек может понадобиться новый модуль, и это всплывёт только при запуске. Поэтому вариант годится при сквозных тестах в CI. Если такой дисциплины нет — **A. alpine**: на 160 MB больше, 38 CVE ОС, зато без риска забыть модуль.
- **Отладка — B. ubuntu:** самый большой (615 MB) и 154 CVE, но glibc и полный набор утилит (`apt install` чего угодно для разбора проблемы), бинарная совместимость с нативными библиотеками.
- **distroless** не выбран, хотя он «безопаснее» на словах: по измерениям он лишь на 34 MB меньше alpine, а уязвимостей ОС у него в 3 раза больше, и отладка сложнее.
