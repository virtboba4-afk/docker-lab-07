# Задание 2. Отделение ненужного от нужного

Файлы: `demo-rest/Dockerfile`, `audit-service/Dockerfile`, `*/Dockerfile.dockerignore`, `compose.yaml`.

Схема каждого Dockerfile:

1. Стадия `build` (`maven:3.9.11-eclipse-temurin-21`): сначала только `pom.xml` и `dependency:go-offline`, затем исходники контрактов и сервиса, `mvn package`, распаковка fat-jar на слои Spring Boot (`java -Djarmode=tools -jar app.jar extract --layers`).
2. Стадия запуска (`eclipse-temurin:21-jre-alpine`): только JRE, пользователь `app`, четыре слоя приложения (`dependencies` → `spring-boot-loader` → `snapshot-dependencies` → `application`) и класс проверки состояния.
3. `ENTRYPOINT ["java", "-jar", "app.jar"]` в exec-форме.

Сырой вывод: `logs/opt-build-1.txt`, `logs/opt-images.txt`, `logs/opt-measure.txt`, `logs/opt-e2e.txt`, `logs/opt-stop-context.txt`, `logs/no-build-tools.txt`.

## До / после

| Метрика | demo-rest до | demo-rest после | audit-service до | audit-service после |
|---|---|---|---|---|
| Размер, DISK USAGE | 1.38 GB | 454 MB (−67%) | 1.08 GB | 351 MB (−68%) |
| Размер, CONTENT SIZE | 509 MB | 152 MB | 368 MB | 103 MB |
| Число слоёв | 13 | 12 | 13 | 12 |
| Пользователь | root | app | root | app |
| Остановка (`docker stop`) | 3.6 s, exit 137 | 0.85 s, exit 143 | 3.6 s, exit 137 | 1.24 s, exit 143 |
| Память в покое | 402 MiB | 215.6 MiB (лимит 256 MiB) | 303.1 MiB | 154.5 MiB (лимит 256 MiB) |

| Метрика системы | До | После |
|---|---|---|
| Суммарный размер (DISK USAGE) | 2.46 GB | 805 MB (−67%) |
| Первая сборка `--no-cache` | 389.7 s | 129.4 s |
| Повторная без изменений | 1.9 s | см. `cache-analysis.md` |
| `up -d` → все готовы | 10.5 s (200 на запрос) | 14.7 s (статус `healthy`) |

Время первой сборки сравнивать с осторожностью: обе сборки идут с `--no-cache` и скачивают зависимости Maven из сети, поэтому на результат сильно влияет скорость интернета в момент замера. Честное сравнение двух подходов на одной сети — в `summary.md`.

Запуск до готовности стал на 4 s дольше, но измеряется строже: раньше — «порт отвечает», теперь — «healthcheck Docker прошёл», а он проверяется раз в 10 s и требует сначала дождаться RabbitMQ.

## Что пропало из образа

```
$ docker run --rm --entrypoint sh books/demo-rest:naive -c 'command -v javac mvn git; find / -name "*.java" | wc -l; du -sh /root/.m2'
javac /opt/java/openjdk/bin/javac   mvn /usr/bin/mvn   git /usr/bin/git
*.java файлов: 56   pom.xml файлов: 5   .m2: 219M   user: root

$ docker run --rm --entrypoint sh books/demo-rest:opt -c '...то же...'
javac нет   jar нет   jshell нет   mvn нет   git нет
*.java файлов: 0   pom.xml файлов: 0   .m2: нет   user: app
```

| Пропало | Где было | Размер |
|---|---|---|
| Полный JDK (javac, jshell, jar) → заменён на JRE | базовый слой | 308 MB → 165 MB |
| Maven и локальный репозиторий `.m2` | `RUN mvn install` | 11 MB + 219 MB |
| Исходники, `pom.xml`, `target/` | `COPY . .`, `RUN mvn` | 83 MB |
| Ubuntu с apt, git, curl, openssh-client | базовые слои maven | 87.6 + 78.3 MB → Alpine 9 MB + 44 MB |

## Сравнение слоёв

```
$ docker image history books/demo-rest:opt (непустые слои)
12.3kB  COPY /hc/HealthCheck.class /hc/
65.5kB  COPY /extracted/application/ ./
4.1kB   COPY /extracted/snapshot-dependencies/ ./
4.1kB   COPY /extracted/spring-boot-loader/ ./
83.6MB  COPY /extracted/dependencies/ ./
32.8kB  RUN addgroup -S app && adduser -S -G app -H -h /app app
165MB   (базовый) установка Temurin JRE 21
44MB    (базовый) apk add fontconfig ttf-dejavu ca-certificates ...
9.09MB  (базовый) alpine-minirootfs
```

- **Исчезли** все слои образа Maven (Ubuntu, apt-пакеты, JDK, Maven) и наш слой `RUN mvn install` на 314 MB.
- **Остались** только слои JRE на Alpine и наши `COPY --from=build`.
- **Почему так:** в итоговый образ попадает только то, что явно скопировано через `COPY --from=build`. Fat-jar разложен на 4 слоя: код приложения (65.5 kB) отделён от библиотек (83.6 MB). При правке кода меняется слой в десятки килобайт, а не jar на 80 MB — его быстрее отправить в registry и скачать на сервер.
- **Промежуточные стадии после сборки** не входят в итоговый образ и не отправляются при `docker push`. Их слои остаются только в кеше BuildKit на машине сборки (видно в `docker buildx du`) и используются при следующей сборке; `docker builder prune` их удаляет.

## Контекст сборки

Контекст обоих образов — корень `java-system`: сервисам нужны соседние модули-контракты, а Docker не может копировать файлы выше контекста. Чтобы не отправлять builder-у весь каталог, у каждого Dockerfile свой файл исключений `Dockerfile.dockerignore` — BuildKit берёт его вместо общего `.dockerignore`. Это белый список: исключено всё (`**`), разрешены только `pom.xml` и `src/main` нужных модулей и класс проверки состояния.

| Образ | Что входит в контекст | Объём файлов контекста |
|---|---|---|
| наивные, без `.dockerignore` | весь каталог: тесты, `.mvn`, `mvnw`, `evidence` с логами, скрипты | 1 290 555 B (растёт с каждым логом) |
| `demo-rest` | 2 контракта + `demo-rest`, только `pom.xml` и `src/main` | 139 157 B (−89%) |
| `audit-service` | контракт событий + `audit-service` | 36 912 B (−97%) |

Объём посчитан по файлам, которые пропускает каждый белый список (`find … | du -cb`). В логе сборки BuildKit показывает меньше (`transferring context: 148.57kB` и `2.75kB` в `logs/opt-build-1.txt`): он передаёт контекст инкрементально и не пересылает файлы, которые уже есть у него с прошлых сборок того же каталога.

Главный эффект не в килобайтах, а в кеше: изменение `README.md`, логов или исходников другого сервиса больше не попадает в контекст и не сбрасывает кеш (см. `cache-analysis.md`). `audit-service` вообще не видит модуль `books-api-contract` и код `demo-rest`.

## Время остановки

В наивном образе команда запуска была `sh -c "java -jar ..."`:

```
$ docker exec books-naive-demo-rest-1 ps -o pid,args
  1 sh -c java -jar demo-rest/target/demo-rest-*.jar
 19 java -jar demo-rest/target/demo-rest-0.0.3-SNAPSHOT.jar
$ docker stop books-naive-demo-rest-1   # 3800 ms, exit=137
```

`docker stop` посылает SIGTERM процессу PID 1 — это `sh`. Shell не передаёт сигнал дочернему `java`, приложение не узнаёт об остановке, и Docker в итоге убивает контейнер через SIGKILL (код 137 = 128 + 9). Корректного завершения нет: незавершённые запросы обрываются.

Исправление: exec-форма `ENTRYPOINT ["java", "-jar", "app.jar"]`, тогда `java` — это PID 1 и получает SIGTERM напрямую.

```
$ docker stop books-demo-rest-1       # 849 ms, exit=143
$ docker stop books-audit-service-1   # 1235 ms, exit=143
$ docker logs books-demo-rest-1
GracefulShutdown : Commencing graceful shutdown. Waiting for active requests to complete
GracefulShutdown : Graceful shutdown complete
```

Код 143 = 128 + 15: процесс сам завершился по SIGTERM.

## Сквозной сценарий после оптимизации

```
$ scripts/e2e.sh compose.yaml
HTTP 201
[AUDIT #1] author.created | Создан автор «E2E-045806 Test» (национальность: RU)
RESULT: OK — событие E2E-045806 дошло до audit-service
```

Результат тот же, что и в задании 1.
