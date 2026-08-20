#!/usr/bin/env bash
# UHIS-2096: purge legacy single-target-Observation Provenance resources.
#
# Works against any psql-reachable Postgres by supplying your own PSQL_CMD;
# defaults to `docker exec -i <container> psql -U postgres -d <db>` for local.
#
# Usage:
#   ./run_cleanup.sh [--dry-run] [--batch-size N] [--sleep-seconds S] \
#                     [--container NAME] [--db NAME]
#
#   Non-local (staging/prod): set PSQL_CMD yourself, e.g.
#   PSQL_CMD="psql -h fhir-db.internal -U spice_app -d fhir_db_prod" ./run_cleanup.sh --dry-run
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CONTAINER="user-service-postgres-1"
DB="fhir_db"
BATCH_SIZE=5000
SLEEP_SECONDS=1
DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --batch-size) BATCH_SIZE="$2"; shift 2 ;;
    --sleep-seconds) SLEEP_SECONDS="$2"; shift 2 ;;
    --container) CONTAINER="$2"; shift 2 ;;
    --db) DB="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

: "${PSQL_CMD:=docker exec -i $CONTAINER psql -U postgres -d $DB}"

echo "=== Pre-flight: candidate count (target: $DB) ==="
$PSQL_CMD -f - < "$SCRIPT_DIR/00_count_candidates.sql"

if $DRY_RUN; then
  echo "--dry-run: stopping after count. No rows deleted."
  exit 0
fi

echo
read -r -p "Have you backed up this database? Proceed with batched deletion? [y/N] " confirm
if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
  echo "Aborted."
  exit 0
fi

total_deleted=0
batch_num=0
start_time=$(date +%s)

while true; do
  remaining=$($PSQL_CMD -t -A -c "
    SELECT count(*) FROM (
      SELECT src_resource_id FROM hfj_res_link
      WHERE src_path = 'Provenance.target'
      GROUP BY src_resource_id
      HAVING count(*) = 1 AND min(target_resource_type) = 'Observation'
    ) t;")
  remaining=$(echo "$remaining" | tr -d '[:space:]')

  if [[ "$remaining" -eq 0 ]]; then
    echo "No candidates remain. Done."
    break
  fi

  batch_num=$((batch_num + 1))
  echo "--- Batch $batch_num: $remaining candidates remaining, deleting up to $BATCH_SIZE ---"
  $PSQL_CMD -v batch_size="$BATCH_SIZE" -f - < "$SCRIPT_DIR/01_delete_batch.sql"

  total_deleted=$((total_deleted + BATCH_SIZE))
  sleep "$SLEEP_SECONDS"
done

elapsed=$(( $(date +%s) - start_time ))
echo "=== Complete. ~$total_deleted candidates processed across $batch_num batches in ${elapsed}s. ==="
echo "Run 00_count_candidates.sql again to confirm 0 remaining."
echo "Postgres does not reclaim disk space on DELETE automatically -- run VACUUM (ANALYZE) on the affected tables, or wait for autovacuum, to reclaim it."
