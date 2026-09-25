# District partitioning (UHIS-1882 / UHIS-1883)

The FHIR store is partitioned **by district** in two layers, on a single Postgres
server (not sharding):

| Layer | Mechanism | Where it lives | Runs how |
| --- | --- | --- | --- |
| **Logical** | HAPI DB Partition Mode — `partition_id` folded into every PK/FK | Flyway `db/migration/V2026_08_02_000__Partition_Mode_Composite_Keys.sql` + partitioning config in `application.yaml` | **Automatic** on app startup |
| **Physical** | Postgres `PARTITION BY LIST (partition_id)` on the hot set | `partitioning/*.sql` (this folder) | **Manual / administrative** — never auto-run |

`partition_id = uhis_db.district.code` (BBS code). Shared/reference resources
(Practitioner, Organization, CodeSystem, ValueSet, …) → partition **0**
(default); clinical resources, including `Location` (household address,
assessment/encounter GPS — always district-scoped, never shared), → the
district's code, e.g. Lalmonirhat → **52**.

This design was de-risked by the local spike **UHIS-1878** (Phases A/B/C, all
successful — see that ticket's comments for the full evidence trail), then
productionised under the epic **UHIS-1882**, whose fhir-server workstream is
sub-task **UHIS-1883**.

## Why two layers, and why the physical one is a separate manual step

- HAPI's DB Partition Mode is a *schema* requirement (Postgres needs the
  partition key in every PK/unique constraint) — it must be in place before
  native partitioning is possible, and HAPI validates against it on every boot.
- Native Postgres partitioning is a heavy, one-time, maintenance-window
  reorganization of the largest tables, and new districts are onboarded over
  time. Neither belongs in a build-time Flyway script that auto-runs on every
  restart — a routine deploy must never trigger a multi-GB rewrite. Flyway is
  scoped to the logical schema HAPI validates against; the physical layer is
  applied deliberately by an operator, using the scripts in this folder.

## Per-district `res_id` blocks (future sharding prep)

Logical partitions alone still share one global `seq_resource_id`. Before a
second district is onboarded, Flyway `V2026_08_14_000__Per_District_Res_Id_Blocks.sql`
establishes permanent numeric ranges so districts can later move to separate
physical DB servers **without renumbering**:

| Block index (onboarding order) | Partitions | Range | Sequence |
| --- | --- | --- | --- |
| 1 | `0` (shared) + `52` (LALMONIRHAT) | `[1, 10^11)` | `seq_resource_id_p1` |
| 2 | next onboarded district | `[10^11, 2*10^11)` | `seq_resource_id_p2` |
| N | … | `[(N-1)*10^11, N*10^11)` | `seq_resource_id_pN` |

Mapping lives in `uhis_res_id_block` (`partition_id` → `block_index`). **Do not**
compute the block from `district.code`. Runtime allocation is
`DistrictResIdSequenceMassager` (`ISequenceValueMassager`); missing mapping or
partition context fails hard — never falls back to the global sequence.

Each `seq_resource_id_pN` is created with **`INCREMENT BY 50`**
(`ResIdBlockConstants.ALLOCATION_BATCH_SIZE`), matching HAPI's own default
pooled-optimizer batch size. `ResIdBlockAllocator` calls `nextval()` once per 50
ids and hands the rest out from an in-memory per-partition cursor, instead of a
DB round trip (and a separate pool connection) per resource created — this is
what lets `generate()` fully replace HAPI's built-in optimizer without a
performance regression. Keep the `INCREMENT BY` in the Flyway migration,
`onboard_district.sql`, and `ResIdBlockConstants.ALLOCATION_BATCH_SIZE` in sync
if this ever changes.

`partitioning/onboard_district.sql` assigns the next `block_index`, creates the
sequence with `MINVALUE`/`MAXVALUE` for that block, and inserts the mapping row.

## fhir-server code changes (UHIS-1883)

What changed to turn the logical layer on, beyond the spike branch
(`spike/uhis-1878-partitioning`):

| File | Change |
| --- | --- |
| `pom.xml` | HAPI `8.8.0` → `8.10.0` (parent), `clinical-reasoning` → `4.9.0`; explicit `spring-security-core` 6.5.7 pin (no longer pulled in transitively by the new HAPI/CR versions — needed by `CrCommonConfig.cqlExecutor()`). |
| `src/main/java/.../common/PartitionModeConfigurer.java` | In request-tenant mode, also registers `SharedTypeDefaultPartitionInterceptor` (fork fix carried from the spike: `PatientIdPartitionInterceptor` now takes a 4th `DaoRegistry` arg). |
| `src/main/java/.../common/SharedTypeDefaultPartitionInterceptor.java` **(new)** | Pins shared/reference resource types (Practitioner, PractitionerRole, Organization, HealthcareService, CodeSystem, ValueSet, ConceptMap, NamingSystem, StructureDefinition, StructureMap, SearchParameter, OperationDefinition, CompartmentDefinition, CapabilityStatement, TerminologyCapabilities, ImplementationGuide) to the default partition on both create and read; returns `null` for everything else so `RequestTenantPartitionInterceptor` assigns the URL-path (district) tenant instead. `Location` is deliberately excluded — it's always district-scoped clinical data (household address, assessment/encounter GPS), never shared. |
| `src/main/resources/application.yaml` | Partition config block (`hapi.fhir.partitioning.*`): `enabled`, `database_partition_mode_enabled`, `request_tenant_partitioning_mode`, `allow_references_across_partitions`, `default_partition_id=0` — all env-overridable. `hibernate.hbm2ddl.auto` default flipped `update` → `validate` (Flyway owns DDL in partition mode; boot must fail loud on schema drift), still env-overridable via `HIBERNATE_HBM2DDL_AUTO`. |
| `src/main/resources/db/migration/V2026_08_02_000__Partition_Mode_Composite_Keys.sql` **(new)** | Encodes the in-place conversion proven in UHIS-1878 Phase B: the 2 column deltas between 8.8 and 8.10 schemas, `partition_id` backfill (shared types → 0, clinical → the single district currently loaded), 19 composite-PK swaps, 26 partition-aware FK re-adds, and partition registration (`INSERT INTO hfj_partition`). Idempotent (`IF NOT EXISTS` / `WHERE … IS NULL`) so it is safe on both a fresh DB and a populated prod-shaped one. Postgres-only; the H2 unit-test profile disables Flyway and runs the classic (non-partitioned) schema instead. |
| `src/test/resources/application-test.yaml` | H2 test profile explicitly overrides `hbm2ddl.auto` back to `update`, since Flyway is off there and Hibernate must create the classic schema itself. |
| `src/test/java/.../ExampleServerDbpmR5IT.java`, `MultitenantServerR4IT.java` | Added `hapi.fhir.partitioning.enabled=true` (new master switch) to the existing partition-mode / multitenant IT test properties. |

Config reference (`application.yaml`):

| Property | Env var | Default | Purpose |
| --- | --- | --- | --- |
| `hapi.fhir.partitioning.enabled` | `FHIR_PARTITION_ENABLED` | `true` | Master switch for the whole partitioning feature |
| `hapi.fhir.partitioning.database_partition_mode_enabled` | `FHIR_PARTITION_DB_MODE` | `true` | HAPI DB Partition Mode (composite PKs) |
| `hapi.fhir.partitioning.request_tenant_partitioning_mode` | `FHIR_PARTITION_REQUEST_TENANT` | `true` | Partition key comes from the URL-path tenant (`/{district}/...`) |
| `hapi.fhir.partitioning.patient_id_partitioning_mode` | `FHIR_PARTITION_PATIENT_ID` | `false` | Alternate (unused) HAPI partitioning-by-patient mode |
| `hapi.fhir.partitioning.allow_references_across_partitions` | `FHIR_PARTITION_ALLOW_XREF` | `true` | Lets district-scoped clinical resources reference shared resources in partition 0 |
| `hapi.fhir.partitioning.default_partition_id` | `FHIR_PARTITION_DEFAULT_ID` | `0` | The shared/reference partition |
| `spring.jpa.properties.hibernate.hbm2ddl.auto` | `HIBERNATE_HBM2DDL_AUTO` | `validate` | Must stay `validate` in partition mode; only H2 tests use `update` |

### Not in scope for UHIS-1883 (tracked elsewhere)

- **Postgres Testcontainers IT** proving the Flyway migration boots `validate`-clean
  against a converted DB — tracked separately as **UHIS-1893**.
- **fhir-mapper** URL-path tenant stamping (facility → district) — **UHIS-1884**.
- **Reader-side partition scoping** for spice/offline/cql services — **UHIS-1885**
  (day-1 launch strategy is cross-partition search, no reader changes required yet).
- **report-etl** partition-aware extraction — **UHIS-1886**.
- The physical/native partitioning runbook below (**UHIS-1882** scope, applied by an
  operator, not shipped as app code).

## Files in this folder

- **`00_prewarm_partition_id_index.sql`** — pre-flight, run any time *before* the
  maintenance window (hours/days ahead, against the live DB): builds a `CONCURRENTLY`
  index on `partition_id` for each hot table. Without it, the shared-slice
  `INSERT`/`DELETE` in `01_` seq-scans the whole (multi-GB, growing) table, because no
  existing index has `partition_id` as a leading column. `01_` consumes and drops it.
- **`01_native_partitioning_initial.sql`** — one-time: convert the existing hot-set
  tables to native LIST partitioning (in place, no bulk rewrite of the large slice).
  Run once per DB, during the cutover, *after* Flyway `V2026_08_02_000` has been applied
  and `00_` has finished. FKs are re-added `NOT VALID` (see `02_`).
- **`02_validate_native_partitioning_fks.sql`** — post-cutover, run once traffic has
  resumed: `VALIDATE CONSTRAINT` on each FK `01_` added `NOT VALID`. Takes only
  `SHARE UPDATE EXCLUSIVE`, so the (data-volume-linked) validation scan runs without
  blocking reads/writes, instead of inline inside the cutover transaction.
- **`onboard_district.sql`** — per new district: create its child partitions, register
  the HAPI partition, assign the next `res_id` block_index / sequence, and insert
  `uhis_res_id_block`. Run *before* that district starts writing. Runs on empty
  partitions, so — unlike `01_`/`02_` — it carries no data-volume cost regardless of how
  large the other districts have grown.
- **`bulk_onboard_scaleup_districts.sql`** (UHIS-2067) — the same three steps as
  `onboard_district.sql` (partition registration, res_id block assignment, native
  children), looped over the 12 known scale-up districts in one pass, since the full
  target list is known upfront. `onboard_district.sql` remains the template for any
  district beyond this batch of 13.
- **`bulk_onboard_remaining_districts.sql`** (UHIS-2597) — same pattern, looped over
  the remaining 51 of Bangladesh's 64 districts (source:
  `_location__202609241727.xlsx`, full code/name list), now that it's available.
  Excludes the 13 districts `bulk_onboard_scaleup_districts.sql` already covers.
  `next_block` is still derived from `MAX(block_index)` at runtime, so it continues
  on from wherever that batch left off.

## Which of these are code vs. which are SOPs

| | Kind | Why |
| --- | --- | --- |
| `V2026_08_02_000__Partition_Mode_Composite_Keys.sql` | **Code** (Flyway) | Ships with the app, auto-runs on boot, reviewed/tested via normal CI. Not yet deployed to any environment, so still safe to hand-edit directly (once it's applied somewhere, Flyway checksums it and a correction becomes a new migration instead). Its FK re-adds (section F) are `NOT VALID` and intentionally left un-validated — a local-speed tradeoff, harmless because a real cutover always continues into `01_`/`02_` below, whose DROP/ADD list fully supersedes section F's FKs anyway (same 26 constraints). A local-only boot (Flyway only, `01_`/`02_` never run) is the one path that keeps them permanently un-validated — fine for local, revisit before this migration is treated as prod-ready. |
| `00_/01_/02_*.sql`, `onboard_district.sql`, `bulk_onboard_scaleup_districts.sql` | **SOP** | Deliberately outside `db/migration` so Flyway never touches them. Checked into the repo for review/history, but *executed* by an operator by hand, per the runbook below — never as part of a deploy. Safe to keep editing/hardening as the runbook improves. |

## Order of operations (cutover)

1. Back up the target DB.
2. Ahead of the window (no lock, safe on a live DB): run `00_prewarm_partition_id_index.sql`.
   ```
   psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 \
        -f partitioning/00_prewarm_partition_id_index.sql
   ```
3. Take the maintenance window. Deploy the fhir-server jar → Flyway applies
   `V2026_08_02_000` (logical conversion) and HAPI boots in DB Partition Mode. Verify it
   comes up `validate`-clean.
4. Run `01_native_partitioning_initial.sql` in a single transaction:
   ```
   psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 --single-transaction \
        -f partitioning/01_native_partitioning_initial.sql
   ```
5. Still in the window: run `bulk_onboard_scaleup_districts.sql` (UHIS-2067) to
   pre-create all 12 known scale-up districts' native children + res_id blocks in one
   pass, instead of 12 later one-off `onboard_district.sql` runs:
   ```
   psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 --single-transaction \
        -f partitioning/bulk_onboard_scaleup_districts.sql
   ```
6. Verify: scoped read prunes to the district child; `res_id` still globally unique;
   row counts unchanged; `hfj_partition` and `uhis_res_id_block` each have all 13
   districts. Close the window, resume traffic.
6a. Once the remaining 51 districts' onboarding data is ready (or in a later
    maintenance window), run `bulk_onboard_remaining_districts.sql` the same way to
    close out all 64:
    ```
    psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 --single-transaction \
         -f partitioning/bulk_onboard_remaining_districts.sql
    ```
    Re-verify `hfj_partition` and `uhis_res_id_block` have all 64 districts afterward.
7. Once traffic has resumed: run `02_validate_native_partitioning_fks.sql` to close out
   the `NOT VALID` FKs left by step 4.
   ```
   psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 \
        -f partitioning/02_validate_native_partitioning_fks.sql
   ```

## The DEFAULT partition

Each hot table has a `DEFAULT` child (`…_pdef`) that catches any `partition_id` without
an explicit child. It guarantees **no write is ever rejected or lost** for an
un-onboarded district — but it is a safety net, not a home:

- Rows in DEFAULT get **no partition pruning**.
- Creating that district's child later, once its rows sit in DEFAULT, forces Postgres
  to **lock and scan** DEFAULT to move them out.

So: **onboard each district (create its child) before its facilities write.** Treat a
non-empty DEFAULT as an alert — it means something wrote for a district that wasn't
provisioned.

## References

- **UHIS-1878** — spike; comments have the full Phase A/B/C evidence and exact SQL this
  migration is based on.
- **UHIS-1882** — epic; district-code scheme, storage-policy decisions, sequencing/risks.
- **UHIS-1883** — this sub-task; fhir-server code changes above.
- **UHIS-2021** — per-district `res_id` blocks (future-sharding prep) above.
- **UHIS-2067** — bulk-onboard the 12 scale-up districts in one pass
  (`bulk_onboard_scaleup_districts.sql`).
- **UHIS-2597** — bulk-onboard the remaining 51 districts
  (`bulk_onboard_remaining_districts.sql`).
- `hapi-postgres-partitioning-scaling.md` (team review doc) — strategic analysis this
  work operationalizes.
