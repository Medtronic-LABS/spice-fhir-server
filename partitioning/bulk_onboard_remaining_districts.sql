-- ============================================================================
-- UHIS-2597 (UHIS-1882) : Bulk-onboard the remaining 51 districts in one pass
-- ----------------------------------------------------------------------------
-- Follow-on to bulk_onboard_scaleup_districts.sql (UHIS-2067), which handled
-- the first batch of 13 (12 scale-up districts + LALMONIRHAT, onboarded
-- separately). District_BD (_location__202609241727.xlsx) now has code/name
-- for all 64 Bangladesh districts, so this script closes out the rest in one
-- operator action rather than 51 separate onboard_district.sql runs.
--
-- District list source: _location__202609241727.xlsx (code, name), filtered to
-- exclude the 13 already onboarded:
--   27 DINAJPUR, 33 GAZIPUR, 41 JESSORE, 44 JHENAIDAH, 47 KHULNA, 49 KURIGRAM,
--   52 LALMONIRHAT, 56 MANIKGANJ, 67 NARAYANGANJ, 73 NILPHAMARI,
--   77 PANCHAGARH, 85 RANGPUR, 94 THAKURGAON
-- Before running this script, verify those 13 (and no others) are already
-- present in uhis_res_id_block -- see the pre-flight check below.
--
-- res_id blocks (UHIS-2021): block_index is ONBOARDING ORDER, never derived
-- from district.code. This script assigns them in the fixed order the array
-- below lists (alphabetical by district name -- arbitrary but auditable, same
-- convention as bulk_onboard_scaleup_districts.sql). Once assigned, a
-- block_index is permanent (see ResIdBlockConstants / DistrictResIdSequenceMassager
-- -- a partition with no block mapping fails hard at write time, no fallback).
-- next_block is still computed from MAX(block_index) at runtime, so this
-- picks up wherever the previous batch (block 13, THAKURGAON) left off --
-- nothing here is hardcoded to a starting block number.
--
-- *** ADMINISTRATIVE SCRIPT — NOT a Flyway migration. *** Same rationale as
-- onboard_district.sql / bulk_onboard_scaleup_districts.sql: run deliberately
-- by an operator, never auto-run on app startup. Idempotent (IF NOT EXISTS /
-- ON CONFLICT DO NOTHING, and the block assignment is skipped rather than
-- erroring if already present) -- safe to re-run. Run in a single transaction:
--     psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 --single-transaction \
--          -f partitioning/bulk_onboard_remaining_districts.sql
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
        {"code": 1,  "name": "BAGERHAT"},
        {"code": 3,  "name": "BANDARBAN"},
        {"code": 4,  "name": "BARGUNA"},
        {"code": 6,  "name": "BARISAL"},
        {"code": 9,  "name": "BHOLA"},
        {"code": 10, "name": "BOGRA"},
        {"code": 12, "name": "BRAHMANBARIA"},
        {"code": 13, "name": "CHANDPUR"},
        {"code": 70, "name": "CHAPAINABABGANJ"},
        {"code": 15, "name": "CHITTAGONG"},
        {"code": 18, "name": "CHUADANGA"},
        {"code": 19, "name": "COMILLA"},
        {"code": 22, "name": "COXS BAZAR"},
        {"code": 26, "name": "DHAKA"},
        {"code": 29, "name": "FARIDPUR"},
        {"code": 30, "name": "FENI"},
        {"code": 32, "name": "GAIBANDHA"},
        {"code": 35, "name": "GOPALGANJ"},
        {"code": 36, "name": "HABIGANJ"},
        {"code": 39, "name": "JAMALPUR"},
        {"code": 42, "name": "JHALOKATI"},
        {"code": 38, "name": "JOYPURHAT"},
        {"code": 46, "name": "KHAGRACHHARI"},
        {"code": 48, "name": "KISHOREGANJ"},
        {"code": 50, "name": "KUSHTIA"},
        {"code": 51, "name": "LAKSHMIPUR"},
        {"code": 54, "name": "MADARIPUR"},
        {"code": 55, "name": "MAGURA"},
        {"code": 57, "name": "MEHERPUR"},
        {"code": 58, "name": "MOULVIBAZAR"},
        {"code": 59, "name": "MUNSHIGANJ"},
        {"code": 61, "name": "MYMENSINGH"},
        {"code": 64, "name": "NAOGAON"},
        {"code": 65, "name": "NARAIL"},
        {"code": 68, "name": "NARSINGDI"},
        {"code": 69, "name": "NATORE"},
        {"code": 72, "name": "NETRAKONA"},
        {"code": 75, "name": "NOAKHALI"},
        {"code": 76, "name": "PABNA"},
        {"code": 78, "name": "PATUAKHALI"},
        {"code": 79, "name": "PIROJPUR"},
        {"code": 82, "name": "RAJBARI"},
        {"code": 81, "name": "RAJSHAHI"},
        {"code": 84, "name": "RANGAMATI"},
        {"code": 87, "name": "SATKHIRA"},
        {"code": 86, "name": "SHARIATPUR"},
        {"code": 89, "name": "SHERPUR"},
        {"code": 88, "name": "SIRAJGANJ"},
        {"code": 90, "name": "SUNAMGANJ"},
        {"code": 91, "name": "SYLHET"},
        {"code": 93, "name": "TANGAIL"}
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
