-- ============================================================================
-- UHIS-1882 / UHIS-1883 : Pre-warm partition_id indexes ahead of the cutover
-- ----------------------------------------------------------------------------
-- Run this ANY TIME before 01_native_partitioning_initial.sql — hours or days
-- ahead of the maintenance window, not during it. CONCURRENTLY takes no
-- exclusive lock, so it runs safely against a live, writing prod DB.
--
-- Why this is needed: 01_native_partitioning_initial.sql moves the small
-- shared (partition_id = 0) slice out of each hot table with
--     INSERT INTO ..._p0 SELECT * FROM ..._p52 WHERE partition_id = 0
--     DELETE FROM ..._p52 WHERE partition_id = 0
-- None of the existing indexes on these tables have partition_id as a
-- *leading* column (checked V1__Create_Tables.sql — it's always a trailing
-- column, there for composite lookups, not for filtering on partition_id
-- alone). Without a dedicated index, both statements above seq-scan the
-- *entire* hot table — multi-GB, growing with every district — even though
-- they only touch a handful of shared/reference rows. That cost is what the
-- CHECK-then-ATTACH trick in step 2 was designed to avoid for the ATTACH
-- itself; this closes the one gap it didn't cover.
--
-- These indexes are transient: 01_native_partitioning_initial.sql drops them
-- once it has used them (a table containing only rows for a single district
-- gets no benefit from an index on the now-constant partition_id column).
--
-- Idempotent / safe to re-run. Run with plain psql (NOT --single-transaction —
-- CONCURRENTLY is not allowed inside a transaction block):
--     psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 \
--          -f partitioning/00_prewarm_partition_id_index.sql
-- ============================================================================

CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_resource_partition_id_prewarm            ON hfj_resource            (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_res_ver_partition_id_prewarm             ON hfj_res_ver             (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_res_link_partition_id_prewarm            ON hfj_res_link            (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_coords_partition_id_prewarm        ON hfj_spidx_coords        (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_date_partition_id_prewarm          ON hfj_spidx_date          (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_number_partition_id_prewarm        ON hfj_spidx_number        (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_quantity_partition_id_prewarm      ON hfj_spidx_quantity      (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_quantity_nrml_partition_id_prewarm ON hfj_spidx_quantity_nrml (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_string_partition_id_prewarm        ON hfj_spidx_string        (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_token_partition_id_prewarm         ON hfj_spidx_token         (partition_id);
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_hfj_spidx_uri_partition_id_prewarm           ON hfj_spidx_uri           (partition_id);
