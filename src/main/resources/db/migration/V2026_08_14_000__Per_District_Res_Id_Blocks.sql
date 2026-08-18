-- ============================================================================
-- Per-district res_id blocks (future physical-sharding prep)
-- ----------------------------------------------------------------------------
-- Replaces the single shared seq_resource_id allocation path with per-block
-- PostgreSQL sequences. Block index is onboarding order, NOT district.code.
--
-- Invariant:
--   block N owns  [ (N-1)*10^11 , N*10^11 )   (district 1 min is 1, not 0)
--   i.e. inclusive range [min, max] with max = N*10^11 - 1
--
-- District 1 (LALMONIRHAT, partition_id=52) and the default/shared partition (0)
-- permanently share block_index 1 so existing IDs need no renumbering.
-- seq_resource_id is left in place for Hibernate bootstrap; application ID
-- allocation for SEQ_RESOURCE_ID goes through DistrictResIdSequenceMassager.
--
-- Per-district sequences increment by 50 (ResIdBlockConstants.ALLOCATION_BATCH_SIZE),
-- matching HAPI's own default pooled-optimizer batch size: the allocator fetches one
-- nextval() per 50 ids and hands the rest out from memory, instead of a DB round trip
-- per resource. Keep this in sync with ResIdBlockConstants.ALLOCATION_BATCH_SIZE and
-- the sequences onboard_district.sql creates for later districts.
-- ============================================================================

CREATE TABLE IF NOT EXISTS uhis_res_id_block (
    partition_id  integer PRIMARY KEY,
    block_index   integer NOT NULL,
    sequence_name text    NOT NULL,
    CONSTRAINT uhis_res_id_block_block_index_positive CHECK (block_index >= 1)
);

-- Multiple partitions may share one block_index (e.g. partition 0 and 52 -> block 1).
CREATE INDEX IF NOT EXISTS uhis_res_id_block_block_index_idx ON uhis_res_id_block (block_index);

DO $$
DECLARE
    v_start bigint;
    v_seq_next bigint;
    v_max_res bigint;
    v_p1_next bigint;
BEGIN
    -- Next value the legacy sequence would produce (respect is_called).
    SELECT CASE WHEN is_called THEN last_value + 1 ELSE last_value END
      INTO v_seq_next
      FROM seq_resource_id;

    SELECT COALESCE(MAX(res_id), 0) + 1 INTO v_max_res FROM hfj_resource;

    v_start := GREATEST(COALESCE(v_seq_next, 1), COALESCE(v_max_res, 1));
    IF v_start < 1 THEN
        v_start := 1;
    END IF;
    IF v_start > 99999999999 THEN
        RAISE EXCEPTION 'District 1 res_id block [1, 10^11) is exhausted (start=%)', v_start;
    END IF;

    -- CREATE SEQUENCE IF NOT EXISTS ignores START WITH when the sequence already exists.
    EXECUTE format(
        'CREATE SEQUENCE IF NOT EXISTS seq_resource_id_p1 AS bigint '
            || 'INCREMENT BY 50 MINVALUE 1 MAXVALUE 99999999999 '
            || 'START WITH %s NO CYCLE',
        v_start
    );

    -- Ensure the next nextval('seq_resource_id_p1') is at least v_start (never below MINVALUE 1).
    SELECT CASE WHEN is_called THEN last_value + 1 ELSE last_value END
      INTO v_p1_next
      FROM seq_resource_id_p1;

    IF v_p1_next IS NULL OR v_p1_next < v_start THEN
        -- is_called=false → next nextval() returns v_start
        PERFORM setval('seq_resource_id_p1', v_start, false);
    END IF;
END $$;

-- Pre-create block 2 so district-2 onboarding only needs mapping + physical children.
CREATE SEQUENCE IF NOT EXISTS seq_resource_id_p2 AS bigint
    INCREMENT BY 50
    MINVALUE 100000000000
    MAXVALUE 199999999999
    START WITH 100000000000
    NO CYCLE;

-- Block index 1: default/shared partition + LALMONIRHAT (onboarding order #1).
-- Both rows intentionally share seq_resource_id_p1 (same numeric block).
INSERT INTO uhis_res_id_block (partition_id, block_index, sequence_name)
VALUES
    (0, 1, 'seq_resource_id_p1'),
    (52, 1, 'seq_resource_id_p1')
ON CONFLICT (partition_id) DO NOTHING;
