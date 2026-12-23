-- ============================================================================
-- Widen hfj_spidx_string value columns to varchar(768) (UHIS-3944)
-- ----------------------------------------------------------------------------
-- HAPI 7.4.0 widened hfj_spidx_string.sp_value_exact / sp_value_normalized from
-- 200 to 768 (HapiFhirJpaMigrationTasks.init740, tasks 20240708.10/.20) and
-- ResourceIndexedSearchParamString.MAX_LENGTH is 768 since then: the extractor
-- truncates string index values to 768, not 200. HAPI ships the ALTER in its own
-- migrator, which this deployment does not run (Flyway owns DDL), and
-- V1__Create_Tables.sql is a HAPI 7.0.2-era dump that still has 200.
--
-- On a database built from V1 a string search-parameter value longer than 200
-- characters (for example an ANC Observation.valueString holding the motherRisks
-- JSON) fails the insert with "value too long for type character varying(200)",
-- which HAPI reports as a misleading HAPI-0549 version conflict.
--
-- Environments upgraded in place are already 768, so this is a no-op there:
-- ALTER ... TYPE to the type a column already has does not rewrite the table.
-- ============================================================================

ALTER TABLE hfj_spidx_string ALTER COLUMN sp_value_exact      TYPE varchar(768);
ALTER TABLE hfj_spidx_string ALTER COLUMN sp_value_normalized TYPE varchar(768);
