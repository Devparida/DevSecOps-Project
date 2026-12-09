FROM eclipse-temurin:17-jre-alpine
RUN addgroup -g 10001 app && adduser -u 10001 -G app -D app
WORKDIR /app
COPY target/*.jar app.jar
USER 10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
