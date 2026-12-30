# SOP: Purging legacy single-target Observation Provenance resources

**Ticket:** UHIS-2096 (subtask of UHIS-2088). **Depends on:** UHIS-2095 (the write-path
fix that stops *creating* new one-per-resource Provenance) — this SOP only cleans up
the pre-existing backlog; it does not need UHIS-2095 deployed to run safely, but you'll
keep re-accumulating new candidates indefinitely if UHIS-2095 hasn't shipped in that
environment yet.

**Scripts in this folder:** `00_count_candidates.sql`, `01_delete_batch.sql`, `run_cleanup.sh`.

## What this deletes, and why it's safe

A Provenance resource is a deletion candidate **only if**:
- it has exactly **one** `Provenance.target` reference, **and**
- that target's resource type is `Observation`.

This is deliberately narrower than "any Provenance targeting an Observation." After
UHIS-2095 ships, a bundle's Provenance can legitimately cover an Observation *alongside*
its Encounter, ServiceRequest, etc. in one consolidated resource with multiple targets —
deleting that would destroy provenance for everything else it covers too. The
single-target rule excludes those by construction: only the old one-target-per-resource
shape (from before the fix) ever matches.

```sql
SELECT src_resource_id
FROM hfj_res_link
WHERE src_path = 'Provenance.target'
GROUP BY src_resource_id
HAVING count(*) = 1 AND min(target_resource_type) = 'Observation';
```

**Why it's safe to delete (verified by code review, not assumed — see UHIS-2096 comments):**
`report-etl` resolves `created_by`/`updated_by` for NCD facts via a fallback chain —
`Encounter.participant` (a native field, no Provenance involved) first, then
Encounter-*targeting* Provenance, and only as a last resort (in 3 of 7 transformer
files) Observation-targeting Provenance. Empirically, **100% of Encounters in local
`fhir_db` have `participant` populated**, so that last-resort path is never actually
exercised. No other backend service reads Provenance back at all.

## Pre-flight checklist (every environment)

1. **Back up the database first.** No exceptions, including local.
   ```bash
   docker exec <postgres-container> pg_dump -U postgres -Fc -d fhir_db > fhir_db_pre-cleanup.dump
   # staging/prod: use that environment's normal pg_dump/snapshot procedure instead
   ```
2. Confirm you're not mid-way through something else that depends on the current
   Provenance shape (no reason expected, per the report-etl review above, but sanity-check
   nothing else in that environment has an open investigation touching Provenance).
3. Run the dry-run count (step 1 below) and sanity-check the number before deleting anything.

## Procedure

All commands run from this folder (`backend/fhir-server/scripts/provenance-cleanup/`).

### 1. Dry-run count

```bash
./run_cleanup.sh --dry-run
```

Local (defaults to `docker exec -i user-service-postgres-1 psql -U postgres -d fhir_db`) needs
no extra setup. For any other environment, override the connection:

```bash
PSQL_CMD="psql -h <host> -U <user> -d fhir_db_prod" ./run_cleanup.sh --dry-run
```

Reports `total_provenance` and `observation_only_candidates`. Sanity-check the second
number is a plausible fraction of the first before proceeding.

### 2. Run the batched delete

```bash
PSQL_CMD="..." ./run_cleanup.sh --batch-size 5000 --sleep-seconds 1
```

Prompts for confirmation (backup reminder), then loops: re-count remaining candidates →
delete one batch (own transaction, all-or-nothing) → sleep → repeat, until 0 remain.

- `--batch-size`: rows per transaction. 5000 ran in ~4-5s/batch locally against a
  ~9GB `fhir_db`; tune down for a busier/larger prod instance, tune `--sleep-seconds`
  up to reduce load/lock contention on a live system.
- Safe to interrupt (Ctrl-C, timeout, connection drop) — each batch is atomic, so a kill
  either commits a whole batch or none of it. Just re-run the same command; it picks up
  wherever the candidate count says it left off.
- If a batch ever errors, **the whole batch rolls back automatically** (verified locally:
  an FK-mapping bug in an early version of `01_delete_batch.sql` errored mid-batch and the
  candidate count afterward was provably unchanged). Fix the script, re-run.

### 3. Verify

```bash
./run_cleanup.sh --dry-run   # observation_only_candidates should now be 0
```

Also spot-check that unrelated resource-type counts are unchanged (they must be —
this script never touches non-Provenance resources):

```sql
SELECT res_type, count(*) FROM hfj_resource GROUP BY res_type ORDER BY 2 DESC;
```

### 4. Reclaim disk space

**Plain `VACUUM` does not shrink the table file** — verified locally: after deleting
199,833 rows, `n_dead_tup` dropped to 0 but `pg_total_relation_size` was byte-identical
before and after a `VACUUM (ANALYZE)`. The freed space becomes reusable by future INSERTs
inside Postgres, but `df`/`pg_total_relation_size` won't show a reduction until you either:

- **`VACUUM FULL <table>`** — rewrites the table, actually shrinks it, but takes an
  **exclusive lock** for the duration (blocks all reads/writes on that table). Verified
  locally: `hfj_resource_p52` went **417MB → 135MB (-67.6%)** in under a second on a
  ~350K-row partition. Fine for local/staging; on prod, a table this size taking a lock
  is a maintenance-window decision, and the big spidx/res_link tables (multi-GB, tens of
  millions of rows) will take meaningfully longer than a second.
- **`pg_repack`** (if installed) — same end result, without the exclusive lock, at the
  cost of extra temporary disk space during the rewrite. Preferred for prod if available.

Run against the tables that actually held the deleted rows — for a partitioned `fhir_db`
(district partition + shared `p0`/`pdef`), that means the specific partition tables, e.g.
`hfj_resource_p<district_code>`, `hfj_res_ver_p<district_code>`,
`hfj_spidx_{token,string,date,number,quantity,uri,coords}_p<district_code>`,
`hfj_res_link_p<district_code>`, `hfj_idx_cmb_tok_nu`, `hfj_idx_cmp_string_uniq`,
`hfj_res_ver_prov`, `hfj_res_tag`, `hfj_res_param_present`, `hfj_history_tag` — not the
empty parent table names (those report `0 bytes`, all data lives in the partitions).

## Local test run (2026-08-19, evidence this SOP works)

- Pre-flight: `327,678` total Provenance, `199,833` candidates.
- Backed up `fhir_db` first (`pg_backup_pre-uhis2096-provenance-cleanup-test_*`).
- Ran `run_cleanup.sh --batch-size 5000`: 40 batches total (28 before a shell timeout
  killed it cleanly between batches, 12 more on resume), ~47s of actual delete time for
  the last 12 batches.
- Post-run: `0` candidates remaining. Provenance count `327,678 → 127,845` (exactly
  `-199,833`, matching the candidate count precisely). **Every other resource type's
  count was byte-for-byte unchanged** (Observation stayed at `182,284`, Encounter at
  `32,299`, etc.) — confirms zero collateral impact.
- `VACUUM FULL hfj_resource_p52`: `417MB → 135MB`.

## Rollback

If something looks wrong after running: restore the pre-cleanup `pg_dump` backup taken
in the pre-flight step. There is no partial-rollback story once a batch has committed —
this is why the backup step is mandatory, not optional.

## Known gotchas (hit locally, worth remembering)

- **`docker exec` needs `-i` to accept piped/heredoc SQL.** Without it, `docker exec
  <container> psql ... < file.sql` silently no-ops (looks like success, does nothing) —
  `docker exec` doesn't attach stdin by default. `run_cleanup.sh` already handles this.
- **Don't infer FK column mappings from names — query `pg_constraint` directly.**
  `hfj_res_ver_prov.res_pid` looks like it should reference `hfj_res_ver.pid`; it actually
  references `hfj_resource.res_id` directly. Assuming the former caused exactly one failed
  (safely rolled-back) batch during local testing. If HAPI ever adds/renames a table in
  this dependency chain, re-run this discovery query against the target environment before
  trusting the table list in `01_delete_batch.sql`:
  ```sql
  SELECT conname, conrelid::regclass AS child_table, confrelid::regclass AS parent_table,
         (SELECT string_agg(a.attname, ',') FROM unnest(conkey) k(attnum)
            JOIN pg_attribute a ON a.attrelid = conrelid AND a.attnum = k.attnum) AS child_cols,
         (SELECT string_agg(a.attname, ',') FROM unnest(confkey) k(attnum)
            JOIN pg_attribute a ON a.attrelid = confrelid AND a.attnum = k.attnum) AS parent_cols
  FROM pg_constraint
  WHERE contype = 'f' AND confrelid IN ('hfj_resource'::regclass, 'hfj_res_ver'::regclass);
  ```

## Prod-specific open items (not yet done — see UHIS-2096)

- Confirm `expunge_enabled`/`allow_multiple_delete`/`delete_expunge_enabled` on the actual
  deployed prod fhir-server config (this SOP's script doesn't depend on any of those — it
  goes direct to Postgres — but they're relevant if a future iteration prefers the FHIR
  REST `$expunge` path instead of direct SQL).
- Pull the real prod candidate count/size via step 1 before deciding on a maintenance
  window — the ~12-20GB figure on file is extrapolated from one production deployment's known Observation
  count, not a live query.
- Decide `VACUUM FULL` vs `pg_repack` for prod's affected partitions given their real size
  and how much lock time is tolerable.
