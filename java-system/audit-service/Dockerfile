# syntax=docker/dockerfile:1
# Задание 2-4: multi-stage. Контекст сборки — корень java-system (нужны модули-контракты).

# ---------- стадия сборки ----------
FROM maven:3.9.11-eclipse-temurin-21 AS build
WORKDIR /src

# 1. Сначала только pom.xml: слой с зависимостями пересобирается лишь при их изменении
COPY books-events-contract/pom.xml books-events-contract/
COPY audit-service/pom.xml audit-service/
RUN mvn -B -q -f books-events-contract/pom.xml dependency:go-offline \
 && mvn -B -q -f audit-service/pom.xml dependency:go-offline -DexcludeGroupIds=edu.rutmiit.demo

# 2. Общий модуль (контракт событий)
COPY books-events-contract/src books-events-contract/src
RUN mvn -B -q -f books-events-contract/pom.xml install -DskipTests

# 3. Код сервиса меняется чаще всего — копируем последним
COPY audit-service/src audit-service/src
RUN mvn -B -q -f audit-service/pom.xml package -DskipTests \
 && cp audit-service/target/audit-service-*.jar /app.jar \
 && java -Djarmode=tools -jar /app.jar extract --layers --destination /extracted

# Утилита проверки состояния для образов без shell/curl
COPY docker/healthcheck/HealthCheck.java /hc/
RUN javac -d /hc /hc/HealthCheck.java

# ---------- стадия запуска ----------
FROM eclipse-temurin:21-jre-alpine
RUN addgroup -S app && adduser -S -G app -H -h /app app
WORKDIR /app
# Слои Spring Boot: от редко меняющихся к часто меняющимся
COPY --from=build /extracted/dependencies/ ./
COPY --from=build /extracted/spring-boot-loader/ ./
COPY --from=build /extracted/snapshot-dependencies/ ./
COPY --from=build /extracted/application/ ./
COPY --from=build /hc/HealthCheck.class /hc/
USER app
EXPOSE 8081
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -Djava.io.tmpdir=/tmp"
HEALTHCHECK --interval=10s --timeout=5s --start-period=60s --retries=5 \
  CMD ["java", "-cp", "/hc", "HealthCheck", "http://localhost:8081/actuator/health"]
# exec-форма: java получает SIGTERM напрямую и завершается быстро
ARG BUILD_VERSION=dev
LABEL org.opencontainers.image.version=$BUILD_VERSION
ENTRYPOINT ["java", "-jar", "app.jar"]
