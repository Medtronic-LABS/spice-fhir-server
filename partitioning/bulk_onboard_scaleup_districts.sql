-- ============================================================================
-- UHIS-2067 (UHIS-1882) : Bulk-onboard the 12 scale-up districts in one pass
-- ----------------------------------------------------------------------------
-- Generalizes onboard_district.sql's single-district pattern (hand-edited
-- code/dname, run once per district as each goes live) into a batch over the
-- full known target list, so all 12 remaining districts get their native
-- child partition, HAPI partition registration, AND permanent res_id block
-- (UHIS-2021) in one operator action instead of 12 separate interventions.
--
-- District list source: Region_BD_UHIS_ScaleUp_13.xlsx (distinct District +
-- District code). Matches the live uhis_db.district.code values already
-- verified in UHIS-1882 (2026-08-02 comment): fully populated, all-numeric,
-- all-distinct, range 27-94. Lalmonirhat (52) already has its native child
-- and its res_id block (shared block 1, with partition 0) and is NOT
-- included here.
--
-- res_id blocks (UHIS-2021): block_index is ONBOARDING ORDER, never derived
-- from district.code. This script assigns them in the fixed order the array
-- below lists — alphabetical, which also happens to be ascending by code for
-- this batch, but that's incidental, not load-bearing. Once assigned, a
-- block_index is permanent (see ResIdBlockConstants / DistrictResIdSequenceMassager
-- - a partition with no block mapping fails hard at write time, no fallback).
-- Block 2's sequence is pre-created by V2026_08_14_000, so the CREATE SEQUENCE
-- below is a no-op for whichever district lands on block 2; blocks 3-13 create
-- their own sequence here.
--
-- *** ADMINISTRATIVE SCRIPT — NOT a Flyway migration. *** Same rationale as
-- onboard_district.sql: run deliberately by an operator, never auto-run on
-- app startup. Idempotent (IF NOT EXISTS / ON CONFLICT DO NOTHING, and the
-- block assignment is skipped rather than erroring if already present) --
-- safe to re-run. Run in a single transaction, right after
-- 01_native_partitioning_initial.sql, in the same maintenance window:
--     psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 --single-transaction \
--          -f partitioning/bulk_onboard_scaleup_districts.sql
--
-- HAPI cache note (same as onboard_district.sql): if fhir-server is RUNNING,
-- register each logical partition via its REST op instead of the INSERT
-- below so HAPI's partition cache updates immediately:
--     POST {base}/DEFAULT/$partition-management-create-partition {id, name}
-- The CREATE TABLE children and res_id block mapping still have to be run
-- here in SQL either way.
-- ============================================================================
DO $$
DECLARE
    districts jsonb := '[
        {"code": 27, "name": "DINAJPUR"},
        {"code": 33, "name": "GAZIPUR"},
        {"code": 41, "name": "JESSORE"},
        {"code": 44, "name": "JHENAIDAH"},
        {"code": 47, "name": "KHULNA"},
        {"code": 49, "name": "KURIGRAM"},
        {"code": 56, "name": "MANIKGANJ"},
        {"code": 67, "name": "NARAYANGANJ"},
        {"code": 73, "name": "NILPHAMARI"},
        {"code": 77, "name": "PANCHAGARH"},
        {"code": 85, "name": "RANGPUR"},
        {"code": 94, "name": "THAKURGAON"}
    ]'::jsonb;
    d          jsonb;
    code       int;
    dname      text;
    t          text;
    hot        text[] := ARRAY[
        'hfj_resource','hfj_res_ver','hfj_res_link',
        'hfj_spidx_coords','hfj_spidx_date','hfj_spidx_number','hfj_spidx_quantity',
        'hfj_spidx_quantity_nrml','hfj_spidx_string','hfj_spidx_token','hfj_spidx_uri'];
    next_block bigint;
    seq_name   text;
    block_size bigint := 100000000000; -- 10^11
    min_id     bigint;
    max_id     bigint;
BEGIN
    SELECT COALESCE(MAX(block_index), 0) INTO next_block FROM uhis_res_id_block;

    FOR d IN SELECT * FROM jsonb_array_elements(districts)
    LOOP
        code  := (d->>'code')::int;
        dname := d->>'name';

        -- 1. Register the HAPI logical partition (skip if using the REST op above).
        INSERT INTO hfj_partition (part_id, part_name, part_desc)
        VALUES (code, code::text, format('District %s (BBS code %s)', dname, code))
        ON CONFLICT (part_id) DO NOTHING;

        -- 2. Assign the next onboarding block_index (NOT district.code) -- idempotent:
        --    skip if this partition already has a res_id block (safe to re-run), instead
        --    of onboard_district.sql's RAISE EXCEPTION, since this script processes many
        --    districts per transaction and one already-onboarded district must not abort
        --    the rest of the batch.
        IF NOT EXISTS (SELECT 1 FROM uhis_res_id_block WHERE partition_id = code) THEN
            next_block := next_block + 1;
            seq_name   := format('seq_resource_id_p%s', next_block);
            min_id     := CASE WHEN next_block = 1 THEN 1 ELSE (next_block - 1) * block_size END;
            max_id     := next_block * block_size - 1;

            -- INCREMENT BY 50 matches ResIdBlockConstants.ALLOCATION_BATCH_SIZE. Keep in sync.
            EXECUTE format(
                'CREATE SEQUENCE IF NOT EXISTS %I AS bigint INCREMENT BY 50 MINVALUE %s MAXVALUE %s START WITH %s NO CYCLE',
                seq_name, min_id, max_id, min_id
            );

            INSERT INTO uhis_res_id_block (partition_id, block_index, sequence_name)
            VALUES (code, next_block, seq_name);

            RAISE NOTICE 'Assigned partition % (%) -> block_index % sequence % range [%, %]',
                code, dname, next_block, seq_name, min_id, max_id;
        END IF;

        -- 3. Create the physical child partition on each hot-set table (instant while
        --    empty). No-op if native LIST partitioning has not been applied yet.
        FOREACH t IN ARRAY hot LOOP
            IF EXISTS (
                SELECT 1 FROM pg_class c
                JOIN pg_partitioned_table pt ON pt.partrelid = c.oid
                WHERE c.relname = t
            ) THEN
                EXECUTE format('CREATE TABLE IF NOT EXISTS %I PARTITION OF %I FOR VALUES IN (%s)',
                               t || '_p' || code, t, code);
            END IF;
        END LOOP;
    END LOOP;
END $$;
