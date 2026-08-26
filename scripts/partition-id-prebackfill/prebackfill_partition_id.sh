#!/usr/bin/env bash
# UHIS-1882/1887: pre-stage the partition_id backfill OUTSIDE Flyway.
#
# Purpose: V2026_08_02_000__Partition_Mode_Composite_Keys.sql's Section B runs ~27
# `UPDATE ... WHERE <col> IS NULL` statements across 24 tables as ONE Postgres
# transaction. On real data volume this holds ACCESS EXCLUSIVE locks on every
# hot-set table for the full duration (measured: hours, sometimes did not finish
# in 15+ hours on an unpurged dataset) and any interruption loses all progress.
#
# This script performs the IDENTICAL backfill logic (same predicates, same source
# of truth, same partition_id values) but batched and committed incrementally, and
# is designed to be run BEFORE the fhir-server deploy that triggers Flyway — even
# against a live-serving fhir-server, since it only fills a nullable column and
# never touches schema/constraints. Because Flyway's own statements are already
# `WHERE <col> IS NULL`, once this script finishes, Flyway's Section B matches 0
# rows per table and completes in seconds during the actual maintenance window.
#
# IMPORTANT — this table/column list is a manual snapshot of
# V2026_08_02_000__Partition_Mode_Composite_Keys.sql taken 2026-08-25. Before
# running this in any environment, diff it against that file's actual current
# content in that environment's fhir-server checkout (`git show uhis-dev:src/main/
# resources/db/migration/V2026_08_02_000__Partition_Mode_Composite_Keys.sql`) —
# if the migration has been edited since, update the backfill_table calls below
# to match, or this script and Flyway will silently disagree on what
# "backfilled" means.
#
# Prerequisites this script assumes are already true (Section A2 of the migration):
#   hfj_res_search_url.partition_id, hfj_res_link.target_res_partition_id,
#   mpi_link.{golden_resource,person,target}_partition_id, npm_package_ver(_res).
#   partition_id, trm_{codesystem,codesystem_ver,concept_map,valueset}.partition_id
# all exist as columns. This script adds them idempotently itself (see
# ensure_columns below) so it also works against a schema that hasn't booted
# fhir-server even once yet.
#
# Progress reporting: each batch's row count comes from the UPDATE statement's
# own command tag (`UPDATE n`), not a fresh COUNT(*) — a fresh full-table
# COUNT(*) WHERE col IS NULL every batch would itself be an unindexed scan and
# could rival the cost of the batch it's measuring. Only two COUNT(*) scans
# happen per table: once up front (to know the total for % / ETA) and once at
# the very end across all tables (final verification).
#
# Usage:
#   ./prebackfill_partition_id.sh [--dry-run] [--batch-size N] [--sleep-seconds S] \
#                                  [--container NAME] [--db NAME] [--district-code N]
#
#   Non-local (staging/prod Cloud SQL): set PSQL_CMD yourself, e.g.
#   PSQL_CMD="psql -h fhir-db.internal -U spice_app -d fhir_db_prod" ./prebackfill_partition_id.sh --dry-run
#
set -euo pipefail

CONTAINER="user-service-postgres-1"
DB="fhir_db"
BATCH_SIZE=50000
SLEEP_SECONDS=0.2
DRY_RUN=false
# Matches the migration's hardcoded seed assignment (line 62 of
# V2026_08_02_000__Partition_Mode_Composite_Keys.sql) — LALMONIRHAT's BBS code.
# Override with --district-code if verifying against an environment seeded with
# a different single district.
DISTRICT_CODE=52

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --batch-size) BATCH_SIZE="$2"; shift 2 ;;
    --sleep-seconds) SLEEP_SECONDS="$2"; shift 2 ;;
    --container) CONTAINER="$2"; shift 2 ;;
    --db) DB="$2"; shift 2 ;;
    --district-code) DISTRICT_CODE="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

: "${PSQL_CMD:=docker exec -i $CONTAINER psql -U postgres -d $DB}"

ts() { date '+%H:%M:%S'; }

# Silent DDL/one-shot statements (ensure_columns) — no progress needed.
psql_c() { $PSQL_CMD -v ON_ERROR_STOP=1 -q -c "$1" >/dev/null; }

# A single scalar value (used only for the up-front total and the final verify —
# NOT inside the per-batch loop).
psql_scalar() { $PSQL_CMD -tA -c "$1" | tr -d '[:space:]'; }

# Runs an UPDATE and returns the row count from its own `UPDATE n` command tag —
# this is what makes per-batch progress reporting free (no extra scan).
psql_update_count() {
  local out
  out=$($PSQL_CMD -v ON_ERROR_STOP=1 -c "$1")
  echo "$out" | grep -oE 'UPDATE [0-9]+' | grep -oE '[0-9]+' | tail -1
}

echo "[$(ts)] === Target: $DB (district code for seed step: $DISTRICT_CODE, batch size: $BATCH_SIZE) ==="

# --- Step 0: ensure the partition-companion columns exist (Section A2, idempotent,
# harmless to re-run even after the real Flyway migration has already added them).
ensure_columns() {
  echo "[$(ts)] --- Ensuring partition-companion columns exist (Section A2 subset) ---"
  psql_c "ALTER TABLE hfj_res_search_url  ADD COLUMN IF NOT EXISTS partition_id integer;"
  psql_c "ALTER TABLE hfj_res_link        ADD COLUMN IF NOT EXISTS target_res_partition_id integer;"
  psql_c "ALTER TABLE mpi_link            ADD COLUMN IF NOT EXISTS golden_resource_partition_id integer;"
  psql_c "ALTER TABLE mpi_link            ADD COLUMN IF NOT EXISTS person_partition_id integer;"
  psql_c "ALTER TABLE mpi_link            ADD COLUMN IF NOT EXISTS target_partition_id integer;"
  psql_c "ALTER TABLE npm_package_ver     ADD COLUMN IF NOT EXISTS partition_id integer;"
  psql_c "ALTER TABLE npm_package_ver_res ADD COLUMN IF NOT EXISTS partition_id integer;"
  psql_c "ALTER TABLE trm_codesystem      ADD COLUMN IF NOT EXISTS partition_id integer;"
  psql_c "ALTER TABLE trm_codesystem_ver  ADD COLUMN IF NOT EXISTS partition_id integer;"
  psql_c "ALTER TABLE trm_concept_map     ADD COLUMN IF NOT EXISTS partition_id integer;"
  psql_c "ALTER TABLE trm_valueset        ADD COLUMN IF NOT EXISTS partition_id integer;"
  echo "[$(ts)]     done"
}

# --- Shared progress printer -----------------------------------------------
# args: label  batch_num  updated_this_batch  cumulative_done  total  table_start_epoch
print_progress() {
  local label=$1 batch_num=$2 updated=$3 done_count=$4 total=$5 table_start=$6
  local now elapsed rate pct remaining eta_str
  now=$(date +%s)
  elapsed=$(( now - table_start ))
  [ "$elapsed" -le 0 ] && elapsed=1
  rate=$(( done_count / elapsed ))
  if [ "$total" -gt 0 ]; then pct=$(( done_count * 100 / total )); else pct=100; fi
  remaining=$(( total - done_count ))
  if [ "$rate" -gt 0 ]; then
    eta_str="$(( remaining / rate ))s"
  else
    eta_str="?"
  fi
  printf "[%s]     %-28s batch %-4d +%-8d done %-10d/%-10d (%3d%%)  %5ds elapsed  ~%6d rows/s  ETA ~%s\n" \
    "$(ts)" "$label" "$batch_num" "$updated" "$done_count" "$total" "$pct" "$elapsed" "$rate" "$eta_str"
}

# --- Post-table reclaim ------------------------------------------------------
# Every UPDATE above is MVCC — it writes a new row version, not an in-place edit —
# so each table accumulates dead tuples equal to the rows just backfilled. Unlike
# Flyway's single-transaction version of this migration (where NOTHING is
# vacuumable until the whole multi-hour transaction commits — confirmed directly:
# autovacuum sits fully idle the entire time), this script commits per batch, so
# dead tuples are vacuumable immediately. Plain `VACUUM (ANALYZE)` only, never
# `VACUUM FULL` here: FULL takes an ACCESS EXCLUSIVE lock, which would defeat the
# whole point of this script being safe to run against a live-serving fhir-server.
# FULL/pg_repack (to actually shrink the files back down) is a separate, optional,
# operator-run step for after the whole pre-backfill finishes — see the checklist.
vacuum_analyze_table() {
  local table=$1
  echo "[$(ts)]     VACUUM (ANALYZE) $table ..."
  $PSQL_CMD -v ON_ERROR_STOP=1 -q -c "VACUUM (ANALYZE) $table;" >/dev/null
}

# --- Step 1 (seed): hfj_resource itself. Same CASE as migration line 54-64, batched.
seed_hfj_resource() {
  local shared_types="'Practitioner','PractitionerRole','Organization','HealthcareService','CodeSystem','ValueSet','ConceptMap','NamingSystem','StructureDefinition','StructureMap','SearchParameter','OperationDefinition','CompartmentDefinition','CapabilityStatement','TerminologyCapabilities','ImplementationGuide'"
  local total done_count=0 batch_num=0 table_start updated
  total=$(psql_scalar "SELECT count(*) FROM hfj_resource WHERE partition_id IS NULL;")
  echo "[$(ts)] --- hfj_resource (seed): $total rows to assign ---"
  if $DRY_RUN || [ "$total" -eq 0 ]; then return; fi
  table_start=$(date +%s)
  while true; do
    batch_num=$((batch_num+1))
    updated=$(psql_update_count "
      UPDATE hfj_resource
      SET partition_id = CASE WHEN res_type IN ($shared_types) THEN 0 ELSE $DISTRICT_CODE END
      WHERE partition_id IS NULL
        AND ctid IN (SELECT ctid FROM hfj_resource WHERE partition_id IS NULL LIMIT $BATCH_SIZE);
    ")
    [ -z "$updated" ] && updated=0
    done_count=$((done_count+updated))
    print_progress "hfj_resource.partition_id" "$batch_num" "$updated" "$done_count" "$total" "$table_start"
    [ "$updated" -eq 0 ] && break
    sleep "$SLEEP_SECONDS"
  done
  vacuum_analyze_table hfj_resource
}

# --- Generic dependent-table batched backfill ---------------------------------
# args: table  join_col  set_col  source_table  source_pk  source_col
backfill_table() {
  local table=$1 join_col=$2 set_col=$3 source_table=$4 source_pk=$5 source_col=$6
  local total done_count=0 batch_num=0 table_start updated
  total=$(psql_scalar "SELECT count(*) FROM $table WHERE $set_col IS NULL;")
  echo "[$(ts)] --- $table.$set_col (join $table.$join_col = $source_table.$source_pk): $total rows to backfill ---"
  if $DRY_RUN || [ "$total" -eq 0 ]; then return; fi
  table_start=$(date +%s)
  while true; do
    batch_num=$((batch_num+1))
    updated=$(psql_update_count "
      UPDATE $table t SET $set_col = r.$source_col
      FROM $source_table r
      WHERE t.$join_col = r.$source_pk
        AND t.$set_col IS NULL
        AND t.ctid IN (SELECT ctid FROM $table WHERE $set_col IS NULL LIMIT $BATCH_SIZE);
    ")
    [ -z "$updated" ] && updated=0
    done_count=$((done_count+updated))
    print_progress "$table.$set_col" "$batch_num" "$updated" "$done_count" "$total" "$table_start"
    [ "$updated" -eq 0 ] && break
    sleep "$SLEEP_SECONDS"
  done
  vacuum_analyze_table "$table"
}

# hfj_res_search_url has no join — flat constant assignment (migration line 86).
backfill_constant() {
  local table=$1 set_col=$2 value=$3
  local total done_count=0 batch_num=0 table_start updated
  total=$(psql_scalar "SELECT count(*) FROM $table WHERE $set_col IS NULL;")
  echo "[$(ts)] --- $table.$set_col := $value (no join): $total rows to backfill ---"
  if $DRY_RUN || [ "$total" -eq 0 ]; then return; fi
  table_start=$(date +%s)
  while true; do
    batch_num=$((batch_num+1))
    updated=$(psql_update_count "
      UPDATE $table SET $set_col = $value
      WHERE $set_col IS NULL
        AND ctid IN (SELECT ctid FROM $table WHERE $set_col IS NULL LIMIT $BATCH_SIZE);
    ")
    [ -z "$updated" ] && updated=0
    done_count=$((done_count+updated))
    print_progress "$table.$set_col" "$batch_num" "$updated" "$done_count" "$total" "$table_start"
    [ "$updated" -eq 0 ] && break
    sleep "$SLEEP_SECONDS"
  done
  vacuum_analyze_table "$table"
}

overall_start=$(date +%s)

ensure_columns
seed_hfj_resource

# Order matches the migration file exactly (lines 68-97) — hfj_history_tag depends
# on hfj_res_ver already being backfilled, so this order is load-bearing, not
# cosmetic. Do not reorder without checking that dependency.
backfill_table hfj_res_ver           res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_res_ver_prov      res_pid            partition_id              hfj_resource res_id partition_id
backfill_table hfj_res_link          src_resource_id    partition_id              hfj_resource res_id partition_id
backfill_table hfj_res_link          target_resource_id target_res_partition_id   hfj_resource res_id partition_id
backfill_table hfj_res_tag           res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_res_param_present res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_idx_cmb_tok_nu    res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_idx_cmp_string_uniq res_id           partition_id              hfj_resource res_id partition_id
backfill_table hfj_history_tag       res_ver_pid        partition_id              hfj_res_ver  pid    partition_id
backfill_table hfj_spidx_coords      res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_spidx_date        res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_spidx_number      res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_spidx_quantity    res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_spidx_quantity_nrml res_id           partition_id              hfj_resource res_id partition_id
backfill_table hfj_spidx_string      res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_spidx_token       res_id             partition_id              hfj_resource res_id partition_id
backfill_table hfj_spidx_uri         res_id             partition_id              hfj_resource res_id partition_id
backfill_constant hfj_res_search_url partition_id 0
backfill_table mpi_link              golden_resource_pid golden_resource_partition_id hfj_resource res_id partition_id
backfill_table mpi_link              person_pid          person_partition_id          hfj_resource res_id partition_id
backfill_table mpi_link              target_pid          target_partition_id          hfj_resource res_id partition_id
backfill_table npm_package_ver       binary_res_id      partition_id              hfj_resource res_id partition_id
backfill_table npm_package_ver_res   binary_res_id      partition_id              hfj_resource res_id partition_id
backfill_table trm_codesystem        res_id             partition_id              hfj_resource res_id partition_id
backfill_table trm_codesystem_ver    res_id             partition_id              hfj_resource res_id partition_id
backfill_table trm_concept_map       res_id             partition_id              hfj_resource res_id partition_id
backfill_table trm_valueset          res_id             partition_id              hfj_resource res_id partition_id

overall_elapsed=$(( $(date +%s) - overall_start ))

if $DRY_RUN; then
  echo "[$(ts)] === Dry-run only: no rows modified. ==="
  exit 0
fi

echo "[$(ts)] === Pre-backfill complete in ${overall_elapsed}s. ==="
echo "[$(ts)] === Verifying: every count below must be 0 before deploying fhir-server. ==="
for spec in \
  "hfj_resource:partition_id" "hfj_res_ver:partition_id" "hfj_res_ver_prov:partition_id" \
  "hfj_res_link:partition_id" "hfj_res_link:target_res_partition_id" "hfj_res_tag:partition_id" \
  "hfj_res_param_present:partition_id" "hfj_idx_cmb_tok_nu:partition_id" \
  "hfj_idx_cmp_string_uniq:partition_id" "hfj_history_tag:partition_id" \
  "hfj_spidx_coords:partition_id" "hfj_spidx_date:partition_id" "hfj_spidx_number:partition_id" \
  "hfj_spidx_quantity:partition_id" "hfj_spidx_quantity_nrml:partition_id" \
  "hfj_spidx_string:partition_id" "hfj_spidx_token:partition_id" "hfj_spidx_uri:partition_id" \
  "hfj_res_search_url:partition_id" "mpi_link:golden_resource_partition_id" \
  "mpi_link:person_partition_id" "mpi_link:target_partition_id" \
  "npm_package_ver:partition_id" "npm_package_ver_res:partition_id" \
  "trm_codesystem:partition_id" "trm_codesystem_ver:partition_id" \
  "trm_concept_map:partition_id" "trm_valueset:partition_id"
do
  table="${spec%%:*}"; col="${spec##*:}"
  remaining=$(psql_scalar "SELECT count(*) FROM $table WHERE $col IS NULL;")
  printf "  %-28s %-30s remaining=%s\n" "$table" "$col" "$remaining"
done
echo "[$(ts)] === If all remaining=0, Flyway's V2026_08_02_000 Section B will be a no-op on next fhir-server boot. ==="
