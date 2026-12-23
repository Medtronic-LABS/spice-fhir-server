# SPICE Customizations on hapi-fhir-jpaserver-starter

This project is based on the upstream [hapi-fhir-jpaserver-starter](https://github.com/hapifhir/hapi-fhir-jpaserver-starter).
The upstream is tracked as a git remote called `upstream`. Future upgrades should use `git merge upstream/master`.

## Tracking the Upstream

```bash
# Add the upstream remote (one-time setup per clone):
git remote add upstream https://github.com/hapifhir/hapi-fhir-jpaserver-starter.git

# Upgrade to a newer upstream release:
git fetch upstream
git diff upstream/master --stat   # how far we have diverged; compare with the list below
git merge upstream/master
# Resolve any conflicts (expected only in the files listed below), then build and test.
```

Prefer configuration (`application.yaml`, env vars) over editing upstream-owned files. When an
upstream file must change, keep the diff minimal (no reformatting) and add it to the list below.

## Custom Files (not in upstream)

These files are entirely SPICE-specific and must be preserved across upgrades:

| File | Purpose |
|---|---|
| `src/main/java/ca/uhn/fhir/jpa/starter/util/AuthenticationInterceptor.java` | Validates Bearer tokens against an external auth service. Registered via `hapi.fhir.custom-interceptor-classes`. |
| `src/main/java/ca/uhn/fhir/jpa/starter/util/FHIRResources.java` | FHIR resource type constants, error codes, and URI regex patterns used by the interceptor. |
| `src/main/java/ca/uhn/fhir/jpa/starter/resid/*` | Per-district `res_id` block allocation (`DistrictResIdSequenceMassager`, mapping lookup, `ResIdBlockConfiguration`). |
| `src/main/java/ca/uhn/fhir/jpa/starter/common/SharedTypeDefaultPartitionInterceptor.java` | Pins shared/reference types to partition 0 under request-tenant partitioning. |
| `src/main/java/ca/uhn/fhir/jpa/starter/common/SinglePartitionInterceptor.java` | Pins every operation to the default partition when running single-partition mode (no district routing). |
| `src/main/resources/db/migration/V2024_*.sql` | Custom Flyway migrations for search parameter extensions and sequence inserts. |
| `src/main/resources/db/migration/V2025_*.sql` | Custom Flyway migrations for geolocation StructureDefinitions and immunization search parameters. |
| `src/main/resources/db/migration/V2026_*.sql` | Partition-mode conversion, per-district `res_id` block sequences, HAPI 8.10 schema-gap columns, single-partition BRAC-seed cleanup. |
| `partitioning/` | Administrative native LIST partitioning + district onboarding scripts (not auto-Flyway). |
| `Dockerfile` | Multi-stage distroless build with OpenTelemetry Java agent. |
| `configs/` | Kubernetes deployment manifests. |
| `charts/` | Helm charts for SPICE deployment. |
| `custom/` | UI overrides (HTML, images). |

## Modified Upstream Files (conflict-prone during upgrades)

These files exist in upstream but have been modified for production use. When merging upstream changes, expect conflicts here:

| File | What We Changed |
|---|---|
| `src/main/resources/application.yaml` | Added `app.*` custom properties; switched datasource from H2 to PostgreSQL; enabled Flyway (incl. a `spring.flyway.placeholders.requestTenantPartitioningMode` entry consumed by `V2026_09_25_000`); registered auth interceptor; set CORS/HikariCP settings via env vars; disabled MCP; added the `hapi.fhir.partitioning.*` block; overrode `hapi.fhir.userRequestRetryVersionConflictsInterceptorEnabled` to default `true` (upstream default is `false`, UHIS-3223); added a `hapi.fhir.logger` block (access-log format without duplicated fields or `${requestParameters}`) and `logging.level.org.opencds.cqf.cql.engine.debug: INFO` (UHIS-3150). |
| `src/main/resources/logback.xml` | `scan="false"` instead of `scan="true" scanPeriod="30 seconds"` (UHIS-3150). One line; cannot be set from a property. |
| `src/main/java/ca/uhn/fhir/jpa/starter/cdshooks/CdsHooksServlet.java` | Full CDS request/response JSON logged at `debug` instead of `info` (two calls, UHIS-3150). Patient and practitioner ids no longer reach INFO logs. |
| `pom.xml` | Added `flyway-core` and `flyway-database-postgresql` dependencies. |
| `charts/hapi-fhir-jpaserver/` | Chart metadata and values tuned for SPICE Kubernetes deployment. |
| `src/main/java/ca/uhn/fhir/jpa/starter/common/PartitionModeConfigurer.java` | **Exists upstream too** (was previously miscategorized in this doc as SPICE-only). Upstream's version has two branches (patient-ID mode, request-tenant mode); SPICE adds a `SharedTypeDefaultPartitionInterceptor` registration inside the request-tenant branch, plus a third `else` branch (single-partition mode, `SinglePartitionInterceptor`) upstream doesn't have. Verified (2026-09-25, dry-run merge against `image/v8.12.0-1`, not committed) that upstream's own changes to this file so far are confined to the constructor's parameter list — merges cleanly alongside both SPICE branches with no line overlap. |
| `src/main/java/ca/uhn/fhir/jpa/starter/common/OnPartitionModeEnabled.java` | Exists upstream; SPICE's version additionally requires `partitioning.enabled=true` (upstream only null-checks `getPartitioning()`). Undocumented until now — found during the 2026-09-25 upgrade-risk review, not itself touched by that review. |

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
| `hapi.fhir.logger.format` | `HAPI_FHIR_LOGGER_FORMAT` | each field once, no `Params` | **Upstream property, non-upstream value** (UHIS-3150). Upstream's Java default repeats fields and logs `${requestParameters}`, which carries search values such as names, phone numbers and identifiers. Do not add `Params[${requestParameters}]` back. |
| `hapi.fhir.userRequestRetryVersionConflictsInterceptorEnabled` | `FHIR_RETRY_VERSION_CONFLICTS_ENABLED` | `true` | **Upstream property, non-upstream default** (upstream ships `false`). Registers `UserRequestRetryVersionConflictsInterceptor`, letting a caller opt a write into a server-side retry on `ResourceVersionConflictException` via `X-Retry-On-Version-Conflict: retry; max-retries=N`. Without it, concurrent updates to one resource both compute `res_ver = N+1` and the loser gets 409/HAPI-0550 — which cost ~160 assessments during the Narayanganj migration (UHIS-3119). fhir-mapper sends the header on every call. Set `false` to disable without a rebuild. |

### Partitioning (`hapi.fhir.partitioning.*`)

District-based partitioning (UHIS-1882) and its single-partition toggle (UHIS-2619/2622). See the
comment block above this section in `application.yaml` for the full design rationale.

| Property | Env Variable | Default | Purpose |
|---|---|---|---|
| `hapi.fhir.partitioning.enabled` | `FHIR_PARTITION_ENABLED` | `true` | Master switch. Must stay `true` on any install that has run `V2026_08_02_000` — the schema's `partition_id` is a `NOT NULL` Postgres partition key, so `false` breaks every write (verified, UHIS-2621), it does not produce a classic schema. |
| `hapi.fhir.partitioning.request_tenant_partitioning_mode` | `FHIR_PARTITION_REQUEST_TENANT` | `true` | `true` = multi-district, URL-path tenant routing (BRAC). `false` = single fixed partition, no district routing (`SinglePartitionInterceptor`, UHIS-2622). Also read directly by Flyway as the `requestTenantPartitioningMode` placeholder (below) — keep the two in sync; they intentionally share this one env var rather than being configured separately. |
| `hapi.fhir.partitioning.patient_id_partitioning_mode` | `FHIR_PARTITION_PATIENT_ID` | `false` | Alternate patient-compartment partitioning strategy; not used by any current UHIS deployment. |
| `hapi.fhir.partitioning.database_partition_mode_enabled` | `FHIR_PARTITION_DB_MODE` | `true` | HAPI's own flag for whether it treats the DB as physically partitioned. Informational only in practice — the schema has been physically partitioned since `V2026_08_02_000` regardless of this setting. |
| `hapi.fhir.partitioning.allow_references_across_partitions` | `FHIR_PARTITION_ALLOW_XREF` | `true` | |
| `hapi.fhir.partitioning.default_partition_id` | `FHIR_PARTITION_DEFAULT_ID` | `0` | The partition shared/reference types are pinned to under multi-district mode, and that `SinglePartitionInterceptor` pins *everything* to under single-partition mode. |
| `hapi.fhir.partitioning.partitioning_include_in_search_hashes` | `FHIR_PARTITION_INCLUDE_HASHES` | `false` | |
| `hapi.fhir.partitioning.conditional_create_duplicate_identifiers_enabled` | `FHIR_PARTITION_COND_CREATE_DUP` | `false` | |
| `hapi.fhir.partitioning.per_district_res_id_blocks_enabled` | `FHIR_PARTITION_PER_DISTRICT_RES_ID` | `true` | Per-district `res_id` sharding-prep (UHIS-2021). Must be `false` in single-partition mode — not because it fails otherwise (it doesn't; `V2026_08_14_000` pre-seeds a partition-0 block), but to avoid needless coupling to BRAC's sharding infrastructure. `ResIdBlockConfiguration` fails fast at boot if this is left `true` in single-partition mode. |
| `spring.flyway.placeholders.requestTenantPartitioningMode` | *(shares `FHIR_PARTITION_REQUEST_TENANT` above)* | `true` | Not a HAPI property — a Flyway placeholder `V2026_09_25_000` uses to decide whether to clean up the BRAC-specific district-52 seed data. Read independently of the `hapi.fhir.partitioning.*` block above because Flyway runs before those beans are wired; the two are kept in lockstep only by both defaulting to the same env var. |

**Non-partitioned installation recipe:** `FHIR_PARTITION_ENABLED=true` (unchanged) +
`FHIR_PARTITION_REQUEST_TENANT=false` + `FHIR_PARTITION_PER_DISTRICT_RES_ID=false`.

**Related properties in other services** (not in this repo, listed here since they're part of the
same feature): `fhir-mapper` and `cql-service` each have their own `app.fhir-partition-mode-enabled`
/ `FHIR_PARTITION_MODE_ENABLED` (default `false`, independent per service, not wired to this repo's
flags). `report-etl` has `fhir.partition_id` / `REPORT_ETL_FHIR_PARTITION_ID` (unset by default; a
non-partitioned install sets it to `0` to match `default_partition_id` above).

## Known Migration Notes

### HAPI FHIR 7→8 Flyway history mismatch
HAPI 7.x applied an internal `V1` schema migration via Flyway. HAPI 8.x no longer ships
that script at the same classpath location, leaving an orphaned row in `flyway_schema_history`
on any database previously running 7.x. This causes a `FlywayValidateException` on startup.

**Fix (permanent, in `application.yaml`):**
```yaml
spring:
  flyway:
    ignore-migration-patterns: "*:missing"
```
This setting is already in place. It tells Flyway to silently skip validation for any history
row whose script is absent from the classpath. It is safe to keep permanently — our own
`V2024_*` / `V2025_*` migrations are present on disk and are unaffected.

New deployments (fresh databases with no prior HAPI 7.x history) are also unaffected.

## Upgrade Checklist

When upgrading to a new upstream version (`git merge image/vX.Y.Z-1`):

1. Resolve conflicts in `application.yaml` — check if upstream added new required settings.
2. Resolve conflicts in `pom.xml` — ensure Flyway dependencies are retained.
3. Check upstream `Dockerfile` for version bumps to the Maven builder image and the
   OpenTelemetry Java agent — these don't appear in `pom.xml` diffs and are easy to miss:
   ```bash
   git diff image/vOLD-1 image/vNEW-1 -- Dockerfile
   ```
4. Check if Helm chart templates changed in ways that affect our deployment (`charts/`).
5. Verify `HapiFhirPostgresDialect` class name hasn't changed (was renamed in v8).
6. Resolve conflicts in `PartitionModeConfigurer.java` — this file exists upstream (see table
   above); expect a conflict in the constructor's parameter list whenever upstream changes it,
   separate from SPICE's own branches in the method body.
7. Run `mvn clean package -DskipTests` to confirm compilation.
8. Run integration tests and smoke-test auth: unauthenticated request should return 401.
9. Smoke-test partitioning explicitly: boot once with the default (multi-district) config and
   once with `FHIR_PARTITION_REQUEST_TENANT=false` (single-partition mode) — a HAPI upgrade could
   change partitioning internals (pointcuts, `RequestPartitionId`, `PartitionSettings`) in ways a
   generic smoke test won't catch. `PartitionModeConfigurerTest`, `SinglePartitionInterceptorTest`,
   `ResIdBlockConfigurationTest`, and the `resid/*IT` Testcontainers suites cover this in CI but
   are worth running explicitly after a merge.

### Verified against image/v8.12.0-1 (2026-09-25)

Did a local dry-run merge (`git merge --no-commit image/v8.12.0-1`, not committed/pushed) to check
whether the single-partition-mode work above (UHIS-2619/2622) adds upgrade risk. Conflicts landed
in exactly the files already called out above — `Dockerfile`, the four `charts/hapi-fhir-jpaserver/`
files, `pom.xml`, `PartitionModeConfigurer.java`, `application.yaml` — nothing new. In
`PartitionModeConfigurer.java` specifically, SPICE's added `else` branch (`SinglePartitionInterceptor`)
and the existing `SharedTypeDefaultPartitionInterceptor` line both merged in cleanly with no conflict
markers; the only conflict was upstream's constructor-signature change (unrelated to partitioning
mode). In `application.yaml`, the new `spring.flyway.placeholders` block and the expanded
`hapi.fhir.partitioning.*` comments also merged in cleanly, outside all four pre-existing conflict
regions. No new migration file conflicts (the whole `db/migration/` directory is SPICE-only).

## HAPI FHIR 9.0.0 / Spring Boot 4 upgrade notes (UHIS-3903 spike)

Merged upstream `image/v9.0.0-1` into `uhis-dev`. Resolutions (build and unit tests only; not yet run against a database, see UHIS-3904):

| File | Resolution |
|---|---|
| `PartitionModeConfigurer.java` + its test | Took upstream's new `TransactionBundleNormalizer` constructor parameter; kept our request-tenant (`SharedTypeDefaultPartitionInterceptor`) and single-partition branches. |
| `pom.xml` | Upstream's parent (HAPI 9.0.0), clinical-reasoning 4.16.0, micrometer BOM; dropped our `spring_boot_version`/`spring_security_version`/`postgresql.version`/`logback_version` pins and the explicit `spring-security-core` dependency (build compiles without it). Kept our Flyway, nimbus-jose-jwt and test-scope re-scoping changes. |
| `application.yaml` | Rebuilt from upstream's file so the diff to upstream is only our functional overrides (~160 lines), not a rewrite: upstream's comments, sections and optional keys are kept verbatim. Effective values were verified identical to our pre-merge config except for upstream keys we did not have before: `binary_storage_minimum_binary_size: 4000`, `logical_urls`, `search_prefetch_thresholds: 13,503,2003,-1`, `bulk_export_file_retention_period_hours: 2`, `spring.application.name`, and the `spring.ai.mcp` block. MCP is kept OFF with `spring.ai.mcp.server.enabled: false` (a one-line override; `McpServerConfig` only activates when true). Re-check the first three in UHIS-3904. |
| `Dockerfile` | Kept ours (distroless, prebuilt WAR); it already uses the Boot 4 `org.springframework.boot.loader.launch.PropertiesLauncher`. Upstream's new build stages were not taken. |
| `charts/hapi-fhir-jpaserver/*` | Replaced with upstream's chart 0.25.0 wholesale (see below). `helm dependency build`, `helm lint` and `helm template` (with and without `autoscaling.enabled`) pass. |
| `AuthenticationInterceptor.java` | Spring 7 removed `HttpStatusCodeException.getRawStatusCode()`; now `getStatusCode().value()`. |

### Helm chart (reviewed during UHIS-3903)

`charts/hapi-fhir-jpaserver` is an old upstream copy (restored in commit 7a3a740, image tag v6.10.1, Bitnami PostgreSQL sub-chart) and nothing in `deploy-scripts` references it; real deployments use the manifests in the deploy-scripts repo. Keeping our copy was not an option because the merge auto-took upstream's `deployment.yaml` and new HPA template, which read `.Values.autoscaling.enabled` and fail on our old `values.yaml`. We therefore adopted upstream's chart:

- Chart 0.25.0 (appVersion 8.8.0, image tag `v8.8.0-1`; it does not yet track HAPI 9.0.0), PostgreSQL sub-chart switched from Bitnami to CloudPirates (`postgresql` values key renamed to `postgres`: breaking for anyone with custom values).
- Adds an HPA (`autoscaling.*`), `extraInitContainers`, resource presets, and stricter pod security defaults (non-root uid/gid 65532, RuntimeDefault seccomp), which match our distroless `nonroot` image.
- Per the minimal-divergence policy (keep upstream files as-is to ease future upgrades) the chart is kept even though unused.
- We lose our earlier loosening of those security contexts and our old image tag. Anyone deploying this chart must set `image.repository`/`image.tag` to our own image.
- Known upstream noise: `helm template` warns `postgres.initContainers: Not a table`.

### Spike 2 findings (UHIS-3904)
- Spring Boot 4 moved Flyway auto-config out of `spring-boot-autoconfigure`: `flyway-core` alone silently skips all migrations. `pom.xml` now adds `spring-boot-starter-flyway`.
- HAPI 9.0.0 adds schema (`bt2_job_attachment*`, wider `hfj_search.search_uuid`, terminology version columns, 3 indexes) that `hbm2ddl=validate` rejects. `V2026_12_10_000__Hapi_9_0_Schema_Gaps.sql` adds them idempotently.
- Single-partition mode requires `FHIR_PARTITION_PER_DISTRICT_RES_ID=false` (existing guard).
