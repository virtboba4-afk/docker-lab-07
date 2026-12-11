# syntax=docker/dockerfile:1
# Задание 6: один и тот же артефакт в разных runtime-образах.
# Стадия сборки берётся из уже собранного образа books/<сервис>-build (docker build --target build).
# Сборка варианта: docker build -f docker/runtime/Dockerfile --target <alpine|ubuntu|distroless|jlink> --build-arg SERVICE=demo-rest .
ARG SERVICE=demo-rest
FROM books/${SERVICE}-build AS build

# ---------- Урезанная JRE: jdeps определяет модули, jlink собирает среду только из них ----------
FROM eclipse-temurin:21-jdk-alpine AS jre-builder
COPY --from=build /extracted /extracted
COPY --from=build /hc /hc
RUN cd /extracted \
 && jdeps --ignore-missing-deps --multi-release 21 -q --print-module-deps \
      --class-path 'dependencies/lib/*:snapshot-dependencies/lib/*' \
      application/app.jar /hc/HealthCheck.class > /modules.txt \
 && echo "jdeps: $(cat /modules.txt)" \
 && jlink --add-modules "$(cat /modules.txt),jdk.crypto.ec,jdk.localedata,jdk.management.agent" \
      --strip-debug --no-man-pages --no-header-files --compress=zip-6 --output /jre \
 && du -sh /jre

# ---------- A. Alpine + JRE (текущий вариант) ----------
FROM eclipse-temurin:21-jre-alpine AS alpine
RUN addgroup -S app && adduser -S -G app -H -h /app app
WORKDIR /app
COPY --from=build /extracted/dependencies/ ./
COPY --from=build /extracted/spring-boot-loader/ ./
COPY --from=build /extracted/snapshot-dependencies/ ./
COPY --from=build /extracted/application/ ./
COPY --from=build /hc/HealthCheck.class /hc/
USER app
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75"
ENTRYPOINT ["java", "-jar", "app.jar"]

# ---------- B. Ubuntu + JRE (glibc, полный набор утилит) ----------
FROM eclipse-temurin:21-jre AS ubuntu
RUN groupadd -r app && useradd -r -g app -d /app -M app
WORKDIR /app
COPY --from=build /extracted/dependencies/ ./
COPY --from=build /extracted/spring-boot-loader/ ./
COPY --from=build /extracted/snapshot-dependencies/ ./
COPY --from=build /extracted/application/ ./
COPY --from=build /hc/HealthCheck.class /hc/
USER app
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75"
ENTRYPOINT ["java", "-jar", "app.jar"]

# ---------- C. Distroless: JRE и libc, без shell и пакетного менеджера ----------
FROM gcr.io/distroless/java21-debian12:nonroot AS distroless
WORKDIR /app
COPY --from=build /extracted/dependencies/ ./
COPY --from=build /extracted/spring-boot-loader/ ./
COPY --from=build /extracted/snapshot-dependencies/ ./
COPY --from=build /extracted/application/ ./
COPY --from=build /hc/HealthCheck.class /hc/
USER nonroot
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75"
ENTRYPOINT ["/usr/bin/java", "-jar", "app.jar"]

# ---------- D. Alpine + урезанная JRE из jlink ----------
FROM alpine:3.20 AS jlink
RUN addgroup -S app && adduser -S -G app -H -h /app app
COPY --from=jre-builder /jre /opt/jre
ENV PATH=/opt/jre/bin:$PATH JAVA_HOME=/opt/jre
WORKDIR /app
COPY --from=build /extracted/dependencies/ ./
COPY --from=build /extracted/spring-boot-loader/ ./
COPY --from=build /extracted/snapshot-dependencies/ ./
COPY --from=build /extracted/application/ ./
COPY --from=build /hc/HealthCheck.class /hc/
USER app
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75"
ENTRYPOINT ["java", "-jar", "app.jar"]
