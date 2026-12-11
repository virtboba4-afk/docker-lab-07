# .dockerignore каждого сервиса

Контекст сборки обоих сервисов — корень `java-system`: им нужны соседние модули-контракты. Поэтому вместо одного общего `.dockerignore` у каждого Dockerfile свой файл исключений рядом с ним — BuildKit сначала ищет `<путь к Dockerfile>.dockerignore`.

Оба файла — белый список: сначала исключено всё (`**`), затем разрешено только нужное. Так новый файл в проекте (лог, архив, `.env`, чужой модуль) не попадёт в контекст, пока его явно не разрешат.

## demo-rest/Dockerfile.dockerignore

| Правило | Зачем |
|---|---|
| `**` | исключить всё: логи и `evidence/`, `README`, `.env` с паролем, `target/`, `.idea/`, `.mvn`, `mvnw`, тесты, Dockerfile, скрипты, код `audit-service` |
| `!books-api-contract/pom.xml`, `!books-api-contract/src/main/**` | контракт REST API — зависимость `demo-rest` |
| `!books-events-contract/pom.xml`, `!books-events-contract/src/main/**` | контракт событий — зависимость `demo-rest` |
| `!demo-rest/pom.xml`, `!demo-rest/src/main/**` | сам сервис; `src/test` не нужен, тесты при сборке образа пропускаются (`-DskipTests`) |
| `!docker/healthcheck/**` | исходник класса проверки состояния |

## audit-service/Dockerfile.dockerignore

То же, но разрешены только `books-events-contract`, `audit-service` и `docker/healthcheck`. Контракт REST API и код `demo-rest` сервису аудита не нужны — и правка в них не сбрасывает его кеш (`cache-analysis.md`, сценарий 2).

## Эффект

| | Контекст | Влияние на кеш |
|---|---|---|
| Без `.dockerignore` (наивный) | 1 290 555 B, весь каталог | правка `README.md` или запись лога → пересборка 74.3 s |
| `demo-rest` | 139 157 B (−89%) | `README.md` не виден, правка `audit-service` не видна |
| `audit-service` | 36 912 B (−97%) | правка `demo-rest` и REST-контракта не видна |

`.env` исключён из контекста в обоих случаях — пароль не может попасть в образ даже по ошибке (`COPY . .`). Числа — `multistage.md`, `cache-analysis.md`.

## Go-сервис: go-service/.dockerignore

Список из задания (`logs/`, `*.log`, `.git`, `*.md`, `.vscode/`, `dist/`, `build/`, `bin/`, `*.exe`, `.env`, `*.local`) плюс `evidence/` и `dockerfiles/`: результаты замеров и сами Dockerfile не нужны внутри образа, а без исключения запись в `evidence/` сбрасывала бы кеш `COPY . .`.
