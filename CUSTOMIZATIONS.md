# SPICE Customizations on hapi-fhir-jpaserver-starter

This project is based on the upstream [hapi-fhir-jpaserver-starter](https://github.com/hapifhir/hapi-fhir-jpaserver-starter).
The upstream is tracked as a git remote called `upstream`. Future upgrades should use `git merge upstream/master`.

## Tracking the Upstream

```bash
# Add the upstream remote (one-time setup per clone):
git remote add upstream https://github.com/hapifhir/hapi-fhir-jpaserver-starter.git

# Upgrade to a newer upstream release:
git fetch upstream
git merge upstream/master
# Resolve any conflicts (expected only in the files listed below), then build and test.
```

## Custom Files (not in upstream)

These files are entirely SPICE-specific and must be preserved across upgrades:

| File | Purpose |
|---|---|
| `src/main/java/ca/uhn/fhir/jpa/starter/util/AuthenticationInterceptor.java` | Validates Bearer tokens against an external auth service. Registered via `hapi.fhir.custom-interceptor-classes`. |
| `src/main/java/ca/uhn/fhir/jpa/starter/util/FHIRResources.java` | FHIR resource type constants, error codes, and URI regex patterns used by the interceptor. |
| `src/main/resources/db/migration/V2024_*.sql` | Custom Flyway migrations for search parameter extensions and sequence inserts. |
| `src/main/resources/db/migration/V2025_*.sql` | Custom Flyway migrations for geolocation StructureDefinitions and immunization search parameters. |
| `Dockerfile` | Multi-stage distroless build with OpenTelemetry Java agent. |
| `configs/` | Kubernetes deployment manifests. |
| `charts/` | Helm charts for SPICE deployment. |
| `custom/` | UI overrides (HTML, images). |

## Modified Upstream Files (conflict-prone during upgrades)

These files exist in upstream but have been modified for production use. When merging upstream changes, expect conflicts here:

| File | What We Changed |
|---|---|
| `src/main/resources/application.yaml` | Added `app.*` custom properties; switched datasource from H2 to PostgreSQL; enabled Flyway; registered auth interceptor; set CORS/HikariCP settings via env vars; disabled MCP. |
| `pom.xml` | Added `flyway-core` and `flyway-database-postgresql` dependencies. |
| `charts/hapi-fhir-jpaserver/` | Chart metadata and values tuned for SPICE Kubernetes deployment. |

## Custom application.yaml Properties

| Property | Env Variable | Default | Purpose |
|---|---|---|---|
| `app.validate-token-api` | `APP_VALIDATE_TOKEN_API` | _(required)_ | URL of the external token validation service |
| `app.auth-enabled` | `FHIR_SERVER_AUTH_ENABLED` | `true` | Set to `false` to disable auth (e.g., local dev) |
| `server.port` | `FHIR_SERVER_PORT` | `8080` | HTTP port |
| `spring.datasource.url` | `FHIR_DATASOURCE_URL` | _(required)_ | PostgreSQL JDBC URL |
| `spring.datasource.username` | `FHIR_DATASOURCE_USERNAME` | _(required)_ | DB username |
| `spring.datasource.password` | `FHIR_DATASOURCE_PASSWORD` | _(required)_ | DB password |
| `hapi.fhir.cors.allow_Credentials` | `HAPI_FHIR_CORS_ALLOW_CREDENTIALS` | `false` | CORS credentials |
| `hapi.fhir.cors.allowed_origin[0]` | `HAPI_FHIR_CORS_ALLOWED_ORIGIN` | `*` | Allowed CORS origin |
| `hapi.fhir.tester.home.server_address` | `HAPI_FHIR_TESTER_HOME_SERVER_ADDRESS` | `http://localhost:8080/fhir` | Tester UI server URL |

## Known Migration Notes

### HAPI FHIR 7→8 Flyway history mismatch
HAPI 7.x applied an internal `V1` schema migration via Flyway. HAPI 8.x no longer ships
that script at the same classpath location, so Flyway would fail with
`Detected applied migration not resolved locally: 1`.

The setting `spring.flyway.ignore-migration-patterns: "*:missing"` in `application.yaml`
suppresses this. It is intentional and safe — it only skips validation for scripts that
are recorded in the DB history but absent from the classpath. Our own `V2024_*` / `V2025_*`
migrations are present and will still run normally.

If you ever need to run `flyway repair` to clean up the history instead, that is also valid
(removes the orphaned V1 row from `flyway_schema_history`), and then this setting can be removed.

## Upgrade Checklist

When upgrading to a new upstream version (`git merge image/vX.Y.Z-1`):

1. Resolve conflicts in `application.yaml` — check if upstream added new required settings.
2. Resolve conflicts in `pom.xml` — ensure Flyway dependencies are retained.
3. Check if Helm chart templates changed in ways that affect our deployment (`charts/`).
4. Verify `HapiFhirPostgresDialect` class name hasn't changed (was renamed in v8).
5. Run `mvn clean package -DskipTests` to confirm compilation.
6. Run integration tests and smoke-test auth: unauthenticated request should return 401.
