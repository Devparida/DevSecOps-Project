FROM eclipse-temurin:17-jre-alpine
RUN apk update && apk upgrade --no-cache \
    && addgroup -g 10001 app && adduser -u 10001 -G app -D app
WORKDIR /app
COPY target/*.jar app.jar
USER 10001
EXPOSE 5000
ENTRYPOINT ["java", "-jar", "app.jar"]
