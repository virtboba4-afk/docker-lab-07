# Задание 1. Наивный запуск: точка отсчёта

Файлы: `demo-rest/Dockerfile.naive`, `audit-service/Dockerfile.naive`, `compose.naive.yaml`.
Одна стадия на сервис: образ `maven:3.9.11-eclipse-temurin-21`, `COPY . .`, `mvn install` и запуск в том же образе. `.dockerignore` нет, healthcheck нет.

Запуск с нуля одной командой:

```
docker compose -f compose.naive.yaml up -d --build
```

Сырой вывод: `logs/naive-build-1.txt`, `logs/naive-build-repeat.txt`, `logs/naive-measure.txt`, `logs/naive-images.txt`, `logs/naive-e2e.txt`, `logs/naive-layer-contents.txt`.

## Замеры

| Метрика | demo-rest | audit-service | Система |
|---|---|---|---|
| Размер (`docker image ls`, DISK USAGE) | 1.38 GB | 1.08 GB | 2.46 GB |
| Размер (CONTENT SIZE, сжатые слои) | 509 MB | 368 MB | 877 MB |
| Число слоёв | 13 | 13 | — |
| Память в покое (`docker stats`) | 402 MiB | 303.1 MiB | 826 MiB вместе с RabbitMQ (120.9 MiB) |
| Время остановки (`docker stop`) | 3.6 s, exit 137 | 3.6 s, exit 137 | — |

| Метрика системы | Значение |
|---|---|
| Первая сборка (`build --no-cache`, обе службы параллельно) | 389.7 s |
| Повторная сборка без изменений | 1.9 s (все шаги `CACHED`) |
| Запуск до готовности (`up -d` → оба сервиса отвечают 200) | 10.5 s |

Размеры сервисов в сумме больше, чем реально занято на диске: оба образа делят базовые слои `maven:3.9.11-eclipse-temurin-21`.

Почти всё время первой сборки — скачивание зависимостей Maven: в `naive-build-1.txt` шаг `RUN mvn ... install` занял 377.8 s, а итоговая компиляция — секунды.

### Подвох с повторной сборкой

Первая «повторная» сборка заняла **80.5 s** вместо секунд. Лог этой самой сборки писался в `evidence/logs/` внутри каталога проекта. Без `.dockerignore` он попадает в контекст, `COPY . .` видит изменившийся файл, и шаг `RUN mvn install` выполняется заново со скачиванием зависимостей. Когда лог писался вне проекта, повторная сборка заняла 1.9 s. Это наглядный аргумент за `.dockerignore` и за отдельный слой зависимостей (см. задание 3).

## Сквозной сценарий

```
$ scripts/e2e.sh compose.naive.yaml
HTTP 201
[AUDIT #2] author.created | Создан автор «E2E-045159 Test» (национальность: RU)
RESULT: OK — событие E2E-045159 дошло до audit-service
```

Наблюдение: наивный Compose не ждёт готовности RabbitMQ. В логе `audit-service` сразу после старта — `AmqpConnectException: Connection refused`, пока брокер не поднялся; Spring переподключается сам, но в этот промежуток события теряются (`demo-rest` перехватывает ошибку отправки и только пишет её в лог).

## Разбор слоёв самого большого образа (`books/demo-rest:naive`, 1.38 GB)

```
$ docker image history books/demo-rest:naive --format "{{.Size}}\t{{.CreatedBy}}"
314MB   RUN mvn -B install -DskipTests -pl demo-rest -am
308MB   RUN set -eux; ARCH=...; ... (установка Temurin JDK 21)
87.6MB  ADD file:... in /   (Ubuntu rootfs)
78.3MB  RUN apt-get install ca-certificates curl git openssh-client
...
```

| Место | Слой | Инструкция | Что внутри |
|---|---|---|---|
| 1 | 314 MB | наш `RUN mvn -B install` | локальный репозиторий Maven `/root/.m2/repository` — 219 MB, 282 jar-файла зависимостей; каталоги `target` с классами и fat-jar (`/app` всего 83 MB) |
| 2 | 308 MB | базовый образ: установка JDK | полный JDK `/opt/java/openjdk` — 294 MB: компилятор `javac`, `jshell`, все модули |
| 3 | 87.6 MB | базовый образ: `ADD` rootfs | Ubuntu с apt, coreutils, bash |

Ни один из трёх слоёв не нужен для запуска: приложению хватает JRE и одного jar. Зависимости при этом лежат в образе дважды — в `.m2` и внутри fat-jar.
