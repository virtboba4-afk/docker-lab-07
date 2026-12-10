# Go-демо: результаты

Сервис `monitoring-api` (Go 1.24 + Gin) из архива преподавателя. Dockerfile каждого варианта лежат в `dockerfiles/Dockerfile.v1`…`v5`.

Окружение: Docker Desktop (Windows), Engine 29.8.1, BuildKit. Сборка каждого варианта `--no-cache`, базовые образы заранее скачаны, поэтому время — это время самой сборки без загрузки.

Источники: `build-times.txt`, `image-ls.txt`, `run-check.txt`, `build-logs/v*.txt`.

## Итоговая таблица

| Вариант | Базовый образ | Размер (DISK USAGE) | Размер (CONTENT SIZE) | Время сборки | Есть shell | Non-root |
|---|---|---|---|---|---|---|
| v1 | golang:1.24 | 1.92 GB | 451 MB | 40.3 s | да | нет (root) |
| v2 | golang:1.24-alpine3.20 | 998 MB | 209 MB | 37.5 s | да | нет (root) |
| v3 | alpine:3.20, multi-stage | 32.8 MB | 8.85 MB | 29.3 s | да | да (`appuser`, uid 100) |
| v4 | scratch | 20.7 MB | 5.21 MB | 29.1 s | нет | да (`appuser`) |
| v5 | distroless static nonroot | 24.8 MB | 5.65 MB | 30.9 s | нет | да (`nonroot`) |

`docker image ls` в Docker 29 (containerd image store) показывает два столбца: DISK USAGE — сколько образ занимает на диске в распакованном виде, CONTENT SIZE — сжатые слои, то есть сколько передаётся при `docker pull`. Цифры эталонного демо (1.32 GB → 694 MB → 22 MB → 14.3 MB → 15.7 MB) ближе к DISK USAGE; порядок величин совпал.

## Что показала проверка (шаг 6)

Для v3, v4, v5 все три endpoint ответили:

```
/health  → {"status":"healthy","version":"1.0.0","uptime_seconds":2}
/ready   → {"status":"ready"}
/metrics → {"goroutines":5,"memory_usage_mb":0,"cpu_cores":16}
```

- v3: `docker container exec svc id` → `uid=100(appuser) gid=101(appgroup)`; shell есть.
- v4 и v5: `docker container exec svc sh` → `exec: "sh": executable file not found in $PATH`, exit 127. Shell в образе нет.
- Остановка всех трёх — 0.67–0.74 s: сервис ловит SIGTERM и завершается сам (`Shutting down server...` / `Server exiting`), Docker не ждёт 10 секунд.

## Выводы

1. Переход v1 → v2 уменьшил образ в 2 раза (1.92 GB → 998 MB): Alpine вместо Debian, но Go SDK всё ещё внутри.
2. Multi-stage (v2 → v3) — главный выигрыш: 998 MB → 32.8 MB, в 30 раз. В итоговый образ попал только бинарник, сертификаты и tzdata; компилятор и исходники остались в стадии `builder`.
3. scratch (v4) — самый маленький (20.7 MB), но без shell и утилит: отлаживать изнутри нельзя.
4. distroless (v5) на 4 MB больше scratch, зато пользователь `nonroot`, сертификаты и tzdata уже есть, Dockerfile проще.
5. Время сборки сократилось с 40.3 s до ~29–31 s: multi-stage-варианты строятся от лёгкого alpine-образа Go, а финальная стадия только копирует файлы.
