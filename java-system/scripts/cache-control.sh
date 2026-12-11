#!/usr/bin/env bash
# Задание 3: контрольный эксперимент (порядок инструкций) и эксперимент с README/.dockerignore.
set -u
cd "$(dirname "$0")/.."
OUT=evidence/logs/cache; mkdir -p $OUT
TMP=${TMPDIR:-/tmp}
SRC=demo-rest/src/main/java/edu/rutmiit/demo/demorest/event/AuthorEventPublisher.java
timed(){ local name=$1 log=$2; shift 2; local s=$(date +%s%N); docker build --progress=plain "$@" > $log 2>&1; local rc=$?; echo "### $name: $(( ($(date +%s%N)-s)/1000000 )) ms (rc=$rc)"; python scripts/parse-build.py $log; echo; }

echo "===== Контрольный эксперимент: правка исходника demo-rest при разном порядке инструкций"
for df in Dockerfile Dockerfile.badorder; do
  git checkout -q -- $SRC
  docker build -q -f demo-rest/$df -t books/demo-rest:order-test . >/dev/null 2>&1   # прогрев кеша
  sed -i 's/Событие отправлено: {}/Событие отправлено (v2): {}/' $SRC
  timed "demo-rest/$df: правка одной строки" $OUT/order-$df.txt -f demo-rest/$df -t books/demo-rest:order-test .
done
git checkout -q -- $SRC

echo "===== Файл вне исходников (README.md), наивный Dockerfile с COPY . ."
rm -f demo-rest/Dockerfile.naive.dockerignore
echo "# java-system" > README.md
docker build -q -f demo-rest/Dockerfile.naive -t books/demo-rest:readme-test . >/dev/null 2>&1
echo "правка README $(date)" >> README.md
timed "naive без .dockerignore: правка README.md" $TMP/readme-1.txt -f demo-rest/Dockerfile.naive -t books/demo-rest:readme-test .
cat > demo-rest/Dockerfile.naive.dockerignore <<'IGN'
# Исключаем всё, что не нужно сборке demo-rest
**/*.md
evidence/
scripts/
**/target/
.idea/
.git/
.env
*.log
**/src/test/
IGN
docker build -q -f demo-rest/Dockerfile.naive -t books/demo-rest:readme-test . >/dev/null 2>&1
echo "правка README $(date)" >> README.md
timed "naive с .dockerignore: правка README.md" $TMP/readme-2.txt -f demo-rest/Dockerfile.naive -t books/demo-rest:readme-test .
cp $TMP/readme-1.txt $OUT/readme-without-dockerignore.txt; cp $TMP/readme-2.txt $OUT/readme-with-dockerignore.txt
rm -f README.md demo-rest/Dockerfile.naive.dockerignore
docker image rm books/demo-rest:order-test books/demo-rest:readme-test >/dev/null 2>&1
