# Example for a Spring Boot service. The pipeline copies the built jar to app.jar.
# Mirror the base image into registry.example.com; the Java version (TBC) must match the service.
FROM registry.example.com/mirror/eclipse-temurin:21-jre
RUN useradd --system --uid 10001 app
WORKDIR /app
COPY app.jar /app/app.jar
USER 10001
EXPOSE 8082
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
