FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /build
COPY pom.xml .
RUN mvn -B -ntp dependency:go-offline
COPY src ./src
RUN mvn -B -ntp -DskipTests package && cp target/desco-0.0.1-SNAPSHOT.jar /app.jar

FROM eclipse-temurin:21-jre-jammy
RUN apt-get update && apt-get install -y --no-install-recommends fontconfig fonts-dejavu-core && rm -rf /var/lib/apt/lists/* && groupadd --system desco && useradd --system --gid desco --create-home desco
WORKDIR /app
COPY --from=build /app.jar /app/app.jar
RUN chown -R desco:desco /app
USER desco
EXPOSE 8080
# PROD siempre: SQL remoto, Brevo, Cloudinary y servicios externos.
# app.brevo.enabled=false desactiva correo (no permite omitir MFA en PROD).
# app.cloudinary.enabled=false omite almacenamiento, sin caer a disco local.
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=60.0", "-Djava.awt.headless=true", "-jar", "/app/app.jar", "--spring.profiles.active=prod", "--app.database.environment=prod", "--app.brevo.enabled=true", "--app.cloudinary.enabled=true", "--app.prod.local-test=false", "--app.factiliza.enabled=true", "--app.email-validation.enabled=true", "--spring.flyway.enabled=true", "--app.notifications.worker-enabled=true"]
