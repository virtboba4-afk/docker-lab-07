#!/usr/bin/env bash
# Задание 4: пользователь процесса, владельцы файлов, read-only, лимит памяти, секреты.
set -u
cd "$(dirname "$0")/.."
export NO_PROXY='*' no_proxy='*' MSYS_NO_PATHCONV=1
for s in demo-rest audit-service; do
  c=books-$s-1
  echo "===== $s"
  echo "\$ docker top $c -o pid,user,args"; docker top $c -o pid,user,args
  echo "\$ docker exec $c id"; docker exec $c id
  echo "\$ docker exec $c ls -ln /app /app/lib | head"; docker exec $c sh -c 'ls -ln /app; ls -ln /app/lib | head -3'
  echo "\$ docker exec $c touch /app/app.jar"; docker exec $c touch /app/app.jar 2>&1; echo "exit=$?"
  echo "\$ docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.Tmpfs}}' $c"; docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.Tmpfs}}' $c
  echo "\$ docker exec $c touch /etc/test"; docker exec $c touch /etc/test 2>&1; echo "exit=$?"
  echo "\$ docker exec $c sh -c 'ls /tmp'  # куда пишет сервис"; docker exec $c sh -c 'ls -la /tmp'
  echo "\$ docker exec $c java -XX:+PrintFlagsFinal -version | grep MaxHeapSize; -XshowSettings:system"
  docker exec $c sh -c 'java -XshowSettings:system -version 2>&1 | grep -iE "Memory Limit|Effective CPU|Provider"; java -XX:+PrintFlagsFinal -version 2>/dev/null | grep -E " MaxHeapSize "' | grep -v JAVA_TOOL
  echo
done
