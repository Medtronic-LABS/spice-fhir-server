-- ============================================================================
-- UHIS-1883 / UHIS-1882 : Native PostgreSQL LIST partitioning for the hot set
-- ----------------------------------------------------------------------------
-- Layer 2 of the two-layer design (after V2026_08_02_000 made the schema DB-partition-mode).
-- Converts the highest-traffic tables to declarative `PARTITION BY LIST (partition_id)` so
-- Postgres physically isolates each district and prunes to a single child on scoped reads.
-- This is transparent to HAPI (Hibernate sees the same logical table).
--
-- Hot set (UHIS-1882 decision 2): hfj_resource, hfj_res_ver, hfj_res_link, hfj_spidx_*.
-- The remaining HFJ tables stay logical-only (composite PK) and can be converted later.
--
-- In-place, NO bulk rewrite of the large slice (proven in UHIS-1878 Phase B): the existing
-- table becomes the LALMONIRHAT (52) child; only the small shared (p0) slice is physically
-- moved; the big p52 slice is ATTACHed as metadata-only (CHECK makes ATTACH skip the scan).
-- A DEFAULT child catches any not-yet-onboarded district code until it gets its own child.
--
-- Two costs still scale with table size, hardened here:
--   * Locating the small p0 slice inside a huge table (step 2's INSERT/DELETE) needs an
--     index on partition_id — none of the existing indexes have it as a leading column, so
--     without one this is a full seq scan of the big table. Run
--     00_prewarm_partition_id_index.sql (CONCURRENTLY, no lock) ahead of this script; step 2
--     uses that index, then drops it once each table no longer needs it.
--   * Re-adding the composite FKs (step 3) against a huge parent normally validates every
--     existing row inline. They're added NOT VALID here to keep them out of this script's
--     transaction; run 02_validate_native_partitioning_fks.sql afterwards (once traffic has
--     resumed) to VALIDATE CONSTRAINT them — that only takes SHARE UPDATE EXCLUSIVE, so it
--     doesn't block reads/writes the way validating inline here would.
--
-- *** ADMINISTRATIVE SCRIPT — NOT a Flyway migration. ***
-- Deliberately OUTSIDE src/main/resources/db/migration so it is NOT auto-run on app startup:
-- the physical reorganization is a heavy, one-time, maintenance-window operation and must be
-- run by an operator during the cutover runbook, never triggered by a routine restart. Flyway
-- does only the logical layer (V2026_08_02_000) that HAPI needs to boot `validate`-clean; this
-- physical layer is applied separately, after it. Run in a single transaction, e.g.:
--     psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 --single-transaction \
--          -f partitioning/01_native_partitioning_initial.sql
--
-- Prereq: V2026_08_02_000 already applied, and 00_prewarm_partition_id_index.sql already run.
-- Postgres-only. Onboard a NEW district's child partition later with onboard_district.sql
-- (also an administrative activity, not Flyway).
-- ============================================================================

-- 1. Drop the composite FKs that reference / originate from the hot-set tables. A table
--    cannot be restructured into a partitioned parent while these constraints stand; they
--    are re-added in step 3 against the new partitioned parents.
ALTER TABLE hfj_idx_cmb_tok_nu      DROP CONSTRAINT IF EXISTS fk_idxcmbtoknu_res_id;
ALTER TABLE hfj_idx_cmp_string_uniq DROP CONSTRAINT IF EXISTS fk_idxcmpstruniq_res_id;
ALTER TABLE hfj_res_link            DROP CONSTRAINT IF EXISTS fk_reslink_source;
ALTER TABLE hfj_res_link            DROP CONSTRAINT IF EXISTS fk_reslink_target;
ALTER TABLE hfj_res_param_present   DROP CONSTRAINT IF EXISTS fk_resparmpres_resid;
ALTER TABLE hfj_res_tag             DROP CONSTRAINT IF EXISTS fk_restag_resource;
ALTER TABLE hfj_res_ver             DROP CONSTRAINT IF EXISTS fk_resource_history_resource;
ALTER TABLE hfj_res_ver_prov        DROP CONSTRAINT IF EXISTS fk_resverprov_res_pid;
ALTER TABLE hfj_history_tag         DROP CONSTRAINT IF EXISTS fk_historytag_history;
ALTER TABLE trm_codesystem          DROP CONSTRAINT IF EXISTS fk_trmcodesystem_res;
ALTER TABLE trm_codesystem_ver      DROP CONSTRAINT IF EXISTS fk_codesysver_res_id;
ALTER TABLE trm_concept_map         DROP CONSTRAINT IF EXISTS fk_trmconceptmap_res;
ALTER TABLE trm_valueset            DROP CONSTRAINT IF EXISTS fk_trmvalueset_res;
ALTER TABLE mpi_link                DROP CONSTRAINT IF EXISTS fk_empi_link_golden_resource;
ALTER TABLE mpi_link                DROP CONSTRAINT IF EXISTS fk_empi_link_person;
ALTER TABLE mpi_link                DROP CONSTRAINT IF EXISTS fk_empi_link_target;
ALTER TABLE npm_package_ver         DROP CONSTRAINT IF EXISTS fk_npm_pkv_resid;
ALTER TABLE npm_package_ver_res     DROP CONSTRAINT IF EXISTS fk_npm_pkvr_resid;
ALTER TABLE hfj_spidx_coords        DROP CONSTRAINT IF EXISTS fkc97mpk37okwu8qvtceg2nh9vn;
ALTER TABLE hfj_spidx_date          DROP CONSTRAINT IF EXISTS fk_sp_date_res;
ALTER TABLE hfj_spidx_number        DROP CONSTRAINT IF EXISTS fk_sp_number_res;
ALTER TABLE hfj_spidx_quantity      DROP CONSTRAINT IF EXISTS fk_sp_quantity_res;
ALTER TABLE hfj_spidx_quantity_nrml DROP CONSTRAINT IF EXISTS fk_sp_quantitynm_res;
ALTER TABLE hfj_spidx_string        DROP CONSTRAINT IF EXISTS fk_spidxstr_resource;
ALTER TABLE hfj_spidx_token         DROP CONSTRAINT IF EXISTS fk_sp_token_res;
ALTER TABLE hfj_spidx_uri           DROP CONSTRAINT IF EXISTS fkgxsreutymmfjuwdswv3y887do;

-- 2. Convert each hot-set table to native LIST partitioning in place:
--    rename existing -> _p52 child; template a _p0 child + the partitioned parent from it
--    (before adding temp CHECKs, so they aren't copied onto the parent); move the shared
--    slice into _p0 (using the prewarmed partition_id index -- see 00_ -- instead of a seq
--    scan of the big table); add district CHECKs so ATTACH is metadata-only; attach; add
--    DEFAULT; drop the prewarm index from both children now that partition_id is constant
--    within each and the index no longer earns its keep.
DO $$
DECLARE
    t        text;
    hot      text[] := ARRAY[
        'hfj_resource','hfj_res_ver','hfj_res_link',
        'hfj_spidx_coords','hfj_spidx_date','hfj_spidx_number','hfj_spidx_quantity',
        'hfj_spidx_quantity_nrml','hfj_spidx_string','hfj_spidx_token','hfj_spidx_uri'];
    prewarm_idx text;
BEGIN
    FOREACH t IN ARRAY hot LOOP
        EXECUTE format('ALTER TABLE %I RENAME TO %I', t, t || '_p52');
        EXECUTE format('CREATE TABLE %I (LIKE %I INCLUDING ALL)', t || '_p0', t || '_p52');
        EXECUTE format('CREATE TABLE %I (LIKE %I INCLUDING ALL) PARTITION BY LIST (partition_id)', t, t || '_p52');
        EXECUTE format('INSERT INTO %I SELECT * FROM %I WHERE partition_id = 0', t || '_p0', t || '_p52');
        EXECUTE format('DELETE FROM %I WHERE partition_id = 0', t || '_p52');
        EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I CHECK (partition_id = 52)', t || '_p52', t || '_tmpchk52');
        EXECUTE format('ALTER TABLE %I ADD CONSTRAINT %I CHECK (partition_id = 0)',  t || '_p0',  t || '_tmpchk0');
        EXECUTE format('ALTER TABLE %I ATTACH PARTITION %I FOR VALUES IN (0)',  t, t || '_p0');
        EXECUTE format('ALTER TABLE %I ATTACH PARTITION %I FOR VALUES IN (52)', t, t || '_p52');
        EXECUTE format('CREATE TABLE %I PARTITION OF %I DEFAULT', t || '_pdef', t);
        EXECUTE format('ALTER TABLE %I DROP CONSTRAINT %I', t || '_p52', t || '_tmpchk52');
        EXECUTE format('ALTER TABLE %I DROP CONSTRAINT %I', t || '_p0',  t || '_tmpchk0');

        -- LIKE ... INCLUDING ALL auto-renames copied indexes (e.g. the prewarm index on the
        -- original table doesn't survive under its literal name onto _p0/the parent) and the
        -- parent's copy becomes a *partitioned* index that auto-adopts the original's copy on
        -- _p52 as its partition-local child -- so the original name can no longer be dropped
        -- directly (Postgres: "cannot drop index ... because index ... requires it"). Find the
        -- top-level partitioned index by structure (single-column, non-PK, on partition_id) and
        -- drop that; it cascades to every partition's local copy in one shot. No-op if
        -- 00_prewarm_partition_id_index.sql was never run (tested against Postgres 16/18).
        SELECT i.relname INTO prewarm_idx
        FROM pg_index ix
        JOIN pg_class i ON i.oid = ix.indexrelid
        JOIN pg_class c ON c.oid = ix.indrelid
        WHERE c.relname = t
          AND c.relkind = 'p'
          AND ix.indnatts = 1
          AND NOT ix.indisprimary
          AND NOT ix.indisunique
          AND ix.indkey[0] = (SELECT a.attnum FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'partition_id');
        IF prewarm_idx IS NOT NULL THEN
            EXECUTE format('DROP INDEX %I', prewarm_idx);
        END IF;
    END LOOP;
END $$;

-- 3. Re-add the partition-aware composite FKs against the now-partitioned parents, NOT VALID
--    so each ADD CONSTRAINT is a metadata-only op instead of scanning the whole parent/child
--    to validate inline. Run 02_validate_native_partitioning_fks.sql afterwards to close them.
--    Requires PG17+ (NOT VALID on/referencing a partitioned table errors pre-17 -- "not yet
--    supported on partitioned tables"); confirmed working on our PG18 target.
ALTER TABLE hfj_idx_cmb_tok_nu      ADD CONSTRAINT fk_idxcmbtoknu_res_id        FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_idx_cmp_string_uniq ADD CONSTRAINT fk_idxcmpstruniq_res_id      FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_link            ADD CONSTRAINT fk_reslink_source            FOREIGN KEY (src_resource_id, partition_id) REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_link            ADD CONSTRAINT fk_reslink_target            FOREIGN KEY (target_resource_id, target_res_partition_id) REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_param_present   ADD CONSTRAINT fk_resparmpres_resid         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_tag             ADD CONSTRAINT fk_restag_resource           FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_ver             ADD CONSTRAINT fk_resource_history_resource FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_ver_prov        ADD CONSTRAINT fk_resverprov_res_pid        FOREIGN KEY (res_pid, partition_id)         REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_history_tag         ADD CONSTRAINT fk_historytag_history        FOREIGN KEY (partition_id, res_ver_pid)     REFERENCES hfj_res_ver(partition_id, pid) NOT VALID;
ALTER TABLE trm_codesystem          ADD CONSTRAINT fk_trmcodesystem_res         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE trm_codesystem_ver      ADD CONSTRAINT fk_codesysver_res_id         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE trm_concept_map         ADD CONSTRAINT fk_trmconceptmap_res         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE trm_valueset            ADD CONSTRAINT fk_trmvalueset_res           FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE mpi_link                ADD CONSTRAINT fk_empi_link_golden_resource FOREIGN KEY (golden_resource_pid, golden_resource_partition_id) REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE mpi_link                ADD CONSTRAINT fk_empi_link_person          FOREIGN KEY (person_pid, person_partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE mpi_link                ADD CONSTRAINT fk_empi_link_target          FOREIGN KEY (target_pid, target_partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE npm_package_ver         ADD CONSTRAINT fk_npm_pkv_resid             FOREIGN KEY (binary_res_id, partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE npm_package_ver_res     ADD CONSTRAINT fk_npm_pkvr_resid            FOREIGN KEY (binary_res_id, partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_coords        ADD CONSTRAINT fkc97mpk37okwu8qvtceg2nh9vn  FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_date          ADD CONSTRAINT fk_sp_date_res               FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_number        ADD CONSTRAINT fk_sp_number_res             FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_quantity      ADD CONSTRAINT fk_sp_quantity_res           FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_quantity_nrml ADD CONSTRAINT fk_sp_quantitynm_res         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_string        ADD CONSTRAINT fk_spidxstr_resource         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_token         ADD CONSTRAINT fk_sp_token_res              FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_uri           ADD CONSTRAINT fkgxsreutymmfjuwdswv3y887do  FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
