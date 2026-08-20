-- Read-only. Reports how many Provenance resources are safe to delete under
-- UHIS-2096's rule: a Provenance is a candidate only if it has EXACTLY ONE
-- Provenance.target reference, and that target is an Observation.
--
-- This correctly excludes consolidated multi-target Provenance created by the
-- UHIS-2095 fix (a bundle's Provenance covering an Observation ALONGSIDE its
-- Encounter/etc. has more than one target row and must never match here) --
-- only legacy single-purpose Provenance from before that fix are candidates.
--
-- Usage: psql -d fhir_db -f 00_count_candidates.sql

SELECT
    (SELECT count(*) FROM hfj_resource WHERE res_type = 'Provenance') AS total_provenance,
    (
        SELECT count(*)
        FROM (
            SELECT src_resource_id
            FROM hfj_res_link
            WHERE src_path = 'Provenance.target'
            GROUP BY src_resource_id
            HAVING count(*) = 1 AND min(target_resource_type) = 'Observation'
        ) candidates
    ) AS observation_only_candidates;
