-- ============================================================================
-- UHIS-1882 : Onboard a NEW district partition (administrative activity, NOT Flyway)
-- ----------------------------------------------------------------------------
-- Run ONCE per district, BEFORE that district's facilities start writing, so its data
-- flows straight into a dedicated child instead of piling into the DEFAULT partition
-- (moving rows out of DEFAULT later takes an ACCESS EXCLUSIVE lock + full scan).
--
-- Also assigns a permanent res_id block (onboarding order → block_index → sequence).
-- Do NOT derive the block from district.code. Block N owns [(N-1)*10^11, N*10^11).
--
-- partition_id = uhis_db.district.code (BBS code). Edit the two values below, then:
--     psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 -f partitioning/onboard_district.sql
--
-- HAPI cache note: if fhir-server is RUNNING, register the logical partition via its REST op
-- instead of the INSERT below so HAPI's partition cache updates immediately:
--     POST {base}/DEFAULT/$partition-management-create-partition  {id: <code>, name: "<code>"}
-- The CREATE TABLE children and res_id block mapping still have to be run here in SQL either way.
-- ============================================================================
DO $$
DECLARE
    code  int  := 33;         -- <-- district.code (= partition_id), e.g. GAZIPUR = 33
    dname text := 'GAZIPUR';  -- <-- district name (description only)
    t     text;
    hot   text[] := ARRAY[
        'hfj_resource','hfj_res_ver','hfj_res_link',
        'hfj_spidx_coords','hfj_spidx_date','hfj_spidx_number','hfj_spidx_quantity',
        'hfj_spidx_quantity_nrml','hfj_spidx_string','hfj_spidx_token','hfj_spidx_uri'];
    next_block int;
    seq_name   text;
    block_size bigint := 100000000000; -- 10^11
    min_id     bigint;
    max_id     bigint;
BEGIN
    IF EXISTS (SELECT 1 FROM uhis_res_id_block WHERE partition_id = code) THEN
        RAISE EXCEPTION 'partition_id % already has a res_id block assignment', code;
    END IF;

    -- 1. Register the HAPI logical partition (skip if you used the REST op above).
    INSERT INTO hfj_partition (part_id, part_name, part_desc)
    VALUES (code, code::text, format('District %s (BBS code %s)', dname, code))
    ON CONFLICT (part_id) DO NOTHING;

    -- 2. Assign next onboarding block_index (NOT district.code).
    SELECT COALESCE(MAX(block_index), 0) + 1 INTO next_block FROM uhis_res_id_block;
    seq_name := format('seq_resource_id_p%s', next_block);
    min_id := CASE WHEN next_block = 1 THEN 1 ELSE (next_block - 1) * block_size END;
    max_id := next_block * block_size - 1;

    -- INCREMENT BY 50 matches ResIdBlockConstants.ALLOCATION_BATCH_SIZE: the allocator
    -- fetches one nextval() per 50 ids and hands the rest out from memory. Keep in sync.
    EXECUTE format(
        'CREATE SEQUENCE IF NOT EXISTS %I AS bigint INCREMENT BY 50 MINVALUE %s MAXVALUE %s START WITH %s NO CYCLE',
        seq_name, min_id, max_id, min_id
    );

    INSERT INTO uhis_res_id_block (partition_id, block_index, sequence_name)
    VALUES (code, next_block, seq_name);

    RAISE NOTICE 'Assigned partition % (%) -> block_index % sequence % range [%, %]',
        code, dname, next_block, seq_name, min_id, max_id;

    -- 3. Create the physical child partition on each hot-set table (instant while empty).
    --    No-op if native LIST partitioning has not been applied yet.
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
END $$;
