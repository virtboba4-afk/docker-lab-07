#!/usr/bin/env bash
# Задание 6: замеры runtime-вариантов. Требует запущенный `docker compose up -d` (нужен rabbitmq в сети books_backend).
set -u
cd "$(dirname "$0")/.."
export NO_PROXY='*' no_proxy='*' MSYS_NO_PATHCONV=1
SERVICE=${1:-demo-rest}; shift; VARIANTS=${*:-alpine ubuntu distroless jlink}
if [ $SERVICE = demo-rest ]; then CPORT=8080; URL=/api; else CPORT=8081; URL=/actuator/health; fi
set -a; . ./.env; set +a
port=18080
for v in $VARIANTS; do
  img=books/$SERVICE:rt-$v; c=rt-$SERVICE-$v; port=$((port+1))
  [ $v = distroless ] && JAVA=/usr/bin/java || JAVA=java
  docker rm -f $c >/dev/null 2>&1
  echo "===== $img"
  echo "size: $(docker image ls $img --format '{{.Size}}') ; layers: $(docker image inspect -f '{{len .RootFS.Layers}}' $img)"
  s=$(date +%s%N)
  docker run -d --name $c --network books_backend -p 127.0.0.1:$port:$CPORT \
    -e SPRING_RABBITMQ_HOST=rabbitmq -e SPRING_RABBITMQ_USERNAME=$RABBITMQ_USER -e SPRING_RABBITMQ_PASSWORD=$RABBITMQ_PASSWORD \
    --read-only --tmpfs /tmp --memory 256m $img >/dev/null
  until [ "$(curl -s -o /dev/null -w '%{http_code}' http://localhost:$port$URL)" = 200 ]; do sleep 0.2; [ $(( ($(date +%s%N)-s)/1000000000 )) -gt 120 ] && { echo TIMEOUT; break; }; done
  echo "time to first 200 on $URL: $(( ($(date +%s%N)-s)/1000000 )) ms"
  docker logs $c 2>&1 | grep -o "Started [A-Za-z]* in [0-9.]* seconds" 
  sleep 20
  echo "idle memory: $(docker stats --no-stream --format '{{.MemUsage}}' $c)"
  echo "process user: $(docker top $c -o pid,uid,args | tail -1 | tr -s ' ' | cut -d' ' -f2) (Config.User=$(docker image inspect -f "{{.Config.User}}" $img))"
  echo "\$ docker exec $c sh -c id"; docker exec $c sh -c id 2>&1 | head -1
  echo "\$ docker exec $c $JAVA -cp /hc HealthCheck http://localhost:$CPORT$URL  (exec-форма, как в HEALTHCHECK CMD [...])"; docker exec $c $JAVA -cp /hc HealthCheck http://localhost:$CPORT$URL >/dev/null 2>&1; echo "exit=$?"
  case $v in
    alpine|jlink) echo "packages (apk): $(docker exec $c sh -c 'apk info 2>/dev/null | wc -l')";;
    ubuntu) echo "packages (dpkg): $(docker exec $c sh -c 'dpkg -l | grep -c ^ii')";;
    distroless) echo "packages (dpkg status.d, считается снаружи): $(docker create --name tmp-$c $img >/dev/null; docker export tmp-$c | tar -t 2>/dev/null | grep -c '^var/lib/dpkg/status.d/[^/]*$'; docker rm tmp-$c >/dev/null)";;
  esac
  docker rm -f $c >/dev/null
  echo
done
