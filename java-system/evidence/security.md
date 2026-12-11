# Задание 4. Безопасный запуск

Сырой вывод: `logs/security-check.txt`, `logs/security-ro-memory.txt`, `logs/secrets-check.txt`, `logs/no-build-tools.txt`.

## Пользователь процесса и владелец файлов

В runtime-стадии создаётся системный пользователь без домашнего каталога и shell-входа, процесс запускается от него (`USER app`):

```dockerfile
RUN addgroup -S app && adduser -S -G app -H -h /app app
...
USER app
```

| | demo-rest | audit-service |
|---|---|---|
| `docker exec … id` | `uid=100(app) gid=101(app)` | `uid=100(app) gid=101(app)` |
| `docker top … -o pid,user,args` | `_rpc  java -jar app.jar` | `_rpc  java -jar app.jar` |
| `ls -ln /app` | `app.jar`, `lib/` — владелец `0 0` (root), права `rw-r--r--` | то же |
| `touch /app/app.jar` | `Permission denied` | `Permission denied` |

`docker top` показывает имя `_rpc`: это имя uid 100 в Linux-ВМ Docker Desktop, у хоста своя таблица пользователей. Важно число — 100, не 0.

Файлы приложения специально оставлены за root (`COPY` без `--chown`): процесс может их читать, но не может подменить. Даже без read-only режима взломанное приложение не перезапишет свой jar или библиотеки.

## Файловая система только для чтения

В `compose.yaml` для обоих сервисов:

```yaml
read_only: true
tmpfs:
  - /tmp:size=64m
```

Сначала запуск без `tmpfs` — сервис не стартует:

```
$ docker run --read-only ... books/demo-rest:opt
status: exited exit=1
WebServerException: Unable to create tempDir. java.io.tmpdir is set to /tmp
FileSystemException: /tmp/tomcat.8080.2065476079270497001: Read-only file system
```

Куда пишет сервис (`ls -la /tmp` в работающем контейнере):

```
hsperfdata_app/                         ← счётчики производительности JVM (jstat, jcmd)
tomcat-docbase.8080.7183810777399693519/ ← рабочий каталог встроенного Tomcat
tomcat.8080.1740821559198659559/         ← временные файлы Tomcat (загрузки multipart и т.п.)
```

Решение без отключения режима: `/tmp` смонтирован как `tmpfs` — в памяти, с лимитом 64 MB, пропадает при перезапуске. Остальная файловая система не пишется:

```
$ docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.Tmpfs}}' books-demo-rest-1
true map[/tmp:size=64m]
$ docker exec books-demo-rest-1 touch /etc/test
touch: cannot touch '/etc/test': Read-only file system
```

## Ограничение памяти 256 MB

`mem_limit: 256m` в `compose.yaml`, в образе `JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=75`.

Что видит JVM:

```
$ docker exec books-demo-rest-1 java -XshowSettings:system -version
    Provider: cgroupv2
    Memory Limit: 256.00M
$ docker exec books-demo-rest-1 java -XX:+PrintFlagsFinal -version | grep MaxHeapSize
   size_t MaxHeapSize = 201326592        ← 192 MiB = 75% от 256 MiB
```

JVM 21 читает лимит из cgroup v2 и считает размер кучи от него, а не от 23 GiB памяти хоста. Без лимита по умолчанию куча была бы 25% памяти хоста — около 5.7 GiB, и контейнер мог бы съесть память соседей. Оставшиеся 64 MiB — на metaspace, стеки потоков, code cache и буферы вне кучи.

Нагрузка: 300 POST + 2700 GET-запросов параллельно (`logs/security-ro-memory.txt`):

```
NAME                    MEM USAGE / LIMIT   MEM %
books-demo-rest-1       214MiB / 256MiB     83.59%
books-audit-service-1   160.8MiB / 256MiB   62.81%
demo-rest: OOMKilled=false RestartCount=0 Health=healthy MemoryLimit=268435456
audit-service: OOMKilled=false RestartCount=0 Health=healthy MemoryLimit=268435456
"totalEntries":300      ← все 300 событий дошли до аудита
```

Запас у `demo-rest` небольшой (≈42 MiB). Если бы его не хватило, ядро убило бы контейнер (`OOMKilled=true`, код 137) без исключения в логах Java, поэтому долю кучи не стоит поднимать выше 75%.

## Секреты

| Секрет | Где используется | Как передаётся | Где хранится |
|---|---|---|---|
| Пароль RabbitMQ `RABBITMQ_PASSWORD` | брокер (`RABBITMQ_DEFAULT_PASS`), оба сервиса (`SPRING_RABBITMQ_PASSWORD`) | переменная окружения при запуске контейнера, Compose подставляет из `.env` | `.env` — локально, в `.gitignore`; в Git — только `.env.example` с заглушкой |
| Логин `RABBITMQ_USER` | там же | там же | там же (не секрет, но настраивается вместе с паролем) |

Других секретов нет: токенов, ключей и паролей к БД система не использует. В `application.*` исходного проекта прописан `guest/guest` — это общеизвестные значения RabbitMQ по умолчанию, которые к тому же работают только с localhost; в Docker они переопределяются переменными.

Почему пароль не попадает в образ: в Dockerfile нет ни `ENV`, ни `ARG` с паролем, `.env` исключён из контекста сборки белым списком `Dockerfile.dockerignore`, переменные с паролем задаются только в `environment:` Compose, то есть при запуске контейнера.

Проверка (`logs/secrets-check.txt`):

```
$ git check-ignore -v .env
java-system/.gitignore:1:.env	.env
$ git ls-files | grep -E "\.env$"
(нет)

$ docker image history --no-trunc books/demo-rest:opt | grep -ciE "password|secret|<пароль>"
0
$ docker image inspect -f '{{json .Config.Env}}' books/demo-rest:opt
["PATH=...","JAVA_HOME=...","LANG=...","JAVA_VERSION=jdk-21.0.13.1+2","JAVA_TOOL_OPTIONS=-XX:MaxRAMPercentage=75 -Djava.io.tmpdir=/tmp"]
$ docker run --rm books/demo-rest:opt — grep -rl '<пароль>' /       → 0 файлов
$ docker run --rm books/demo-rest:opt — find / -name ".env*"         → 0 файлов
```

То же для `books/audit-service:opt`. Пароль виден только в окружении запущенного контейнера (`docker inspect books-demo-rest-1`) — это неизбежно для переменных окружения, поэтому доступ к Docker API на сервере должен быть ограничен. Следующий шаг — Docker secrets (файл в `/run/secrets/`), их не видно в `docker inspect`.

В наивном варианте (`compose.naive.yaml`) пароль `books-naive-pass` записан прямо в Compose-файле, который лежит в Git, — так делать нельзя.
