-- ============================================================================
-- UHIS-2619/2622: remove the BRAC-specific district-52 (LALMONIRHAT) seed for
-- installs that will run in single-partition mode
-- ----------------------------------------------------------------------------
-- V2026_08_02_000 and V2026_08_14_000 unconditionally seed a partition-52
-- (LALMONIRHAT) row into hfj_partition and uhis_res_id_block on every fresh
-- database. That's correct for BRAC's rollout (every BRAC environment IS
-- LALMONIRHAT-first) but wrong for an install that will run in single-partition
-- mode (UHIS-2622, request_tenant_partitioning_mode=false): it has no districts,
-- and a stray "District LALMONIRHAT" row in hfj_partition is confusing, unused
-- metadata (e.g. visible via HAPI's $partition-management-list-partitions).
--
-- Those two migrations are already applied on real BRAC environments (dev,
-- training, ...) and are NOT edited here — this migration instead cleans up
-- after them, gated on the config this specific install actually boots with,
-- via the requestTenantPartitioningMode Flyway placeholder (application.yaml).
-- On a BRAC install (placeholder = true) this is a no-op: the district-52 rows
-- stay exactly as V2026_08_02_000/V2026_08_14_000 left them.
--
-- Partition 0's own uhis_res_id_block row is left alone either way: it's the
-- correct default-partition mapping, not BRAC-specific, and harmless to keep
-- even in single-partition mode (where per_district_res_id_blocks_enabled is
-- separately set to false, so it goes unused regardless — see
-- ResIdBlockConfiguration).
--
-- NOTE for future migration authors: this is the second migration (after
-- V2026_08_02_000) to seed resource-adjacent reference data with a hardcoded
-- partition/district value. If you add a new migration that seeds anything
-- BRAC-specific (a district code, a partition id, ...), gate it the same way
-- rather than baking it into every fresh install unconditionally.
-- ============================================================================

DO $$
BEGIN
    IF NOT ${requestTenantPartitioningMode} THEN
        DELETE FROM uhis_res_id_block WHERE partition_id = 52;
        DELETE FROM hfj_partition WHERE part_id = 52;
    END IF;
END $$;
