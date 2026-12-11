#!/usr/bin/env bash
# Задание 3: сценарии пересборки оптимизированной системы. Каждый сценарий откатывается через git.
set -u
cd "$(dirname "$0")/.."
OUT=evidence/logs/cache; mkdir -p $OUT
build(){ # $1 = имя сценария, остальные аргументы — для docker compose build
  local name=$1; shift
  local s=$(date +%s%N)
  docker compose -f compose.build.yaml build --progress=plain "$@" > $OUT/$name.txt 2>&1
  local ms=$(( ($(date +%s%N)-s)/1000000 ))
  echo "### $name: $ms ms (rc=$?)"
  python scripts/parse-build.py $OUT/$name.txt
  echo
}
reset(){ git checkout -q -- . ; docker compose -f compose.build.yaml build -q >/dev/null 2>&1; }

reset
build 1-no-changes

sed -i 's/Событие отправлено: {}/Событие отправлено (v2): {}/' demo-rest/src/main/java/edu/rutmiit/demo/demorest/event/AuthorEventPublisher.java
build 2-edit-demo-rest-source
reset

sed -i 's/^public final class RoutingKeys/\/\/ cache experiment: правка общего модуля\npublic final class RoutingKeys/' books-events-contract/src/main/java/edu/rutmiit/demo/events/RoutingKeys.java
grep -q "cache experiment" books-events-contract/src/main/java/edu/rutmiit/demo/events/RoutingKeys.java || echo "WARN: правка контракта не применилась"
build 3-edit-shared-contract
reset

python - <<'PY'
p='demo-rest/pom.xml'; s=open(p,encoding='utf-8').read()
s=s.replace('\n    <dependencies>\n','\n    <dependencies>\n        <dependency>\n            <groupId>org.apache.commons</groupId>\n            <artifactId>commons-lang3</artifactId>\n        </dependency>\n',1)
open(p,'w',encoding='utf-8',newline='\n').write(s)
PY
build 4-add-dependency-demo-rest
reset

build 5-build-arg --build-arg BUILD_VERSION=1.0.1
reset

docker pull -q eclipse-temurin:21-jre >/dev/null 2>&1
sed -i 's#^FROM eclipse-temurin:21-jre-alpine#FROM eclipse-temurin:21-jre#; s#RUN addgroup -S app \&\& adduser -S -G app -H -h /app app#RUN groupadd -r app \&\& useradd -r -g app -d /app -M app#' demo-rest/Dockerfile audit-service/Dockerfile
build 6-change-base-image
reset
