-- Deletes ONE batch of legacy single-target-Observation Provenance resources
-- (see 00_count_candidates.sql for the exact candidate rule) and every row
-- that references them across HAPI's internal bookkeeping tables, in one
-- transaction. Safe to run repeatedly (e.g. in a loop) until
-- 00_count_candidates.sql reports 0 remaining -- each run just picks up
-- whatever still matches.
--
-- Table list validated by hand against pg_constraint FKs targeting
-- hfj_resource (UHIS-2096 investigation) -- do not trim this list without
-- re-running that same FK discovery query, HAPI versions can add tables.
--
-- Usage: psql -d fhir_db -v batch_size=5000 -f 01_delete_batch.sql

\set ON_ERROR_STOP on

BEGIN;

CREATE TEMP TABLE _prov_batch AS
SELECT src_resource_id AS res_id
FROM (
    SELECT src_resource_id, count(*) AS n_targets, min(target_resource_type) AS only_type
    FROM hfj_res_link
    WHERE src_path = 'Provenance.target'
    GROUP BY src_resource_id
    HAVING count(*) = 1
) candidates
WHERE only_type = 'Observation'
LIMIT :batch_size;

CREATE INDEX ON _prov_batch (res_id);

SELECT count(*) AS this_batch_size FROM _prov_batch;

DELETE FROM hfj_spidx_coords        WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_spidx_date          WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_spidx_number        WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_spidx_quantity      WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_spidx_quantity_nrml WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_spidx_string        WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_spidx_token         WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_spidx_uri           WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_idx_cmb_tok_nu      WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_idx_cmp_string_uniq WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_res_param_present   WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_res_tag             WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_res_link
      WHERE src_resource_id    IN (SELECT res_id FROM _prov_batch)
         OR target_resource_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_history_tag
      WHERE res_ver_pid IN (SELECT pid FROM hfj_res_ver WHERE res_id IN (SELECT res_id FROM _prov_batch));
DELETE FROM hfj_res_ver_prov
      WHERE res_pid IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_res_ver             WHERE res_id IN (SELECT res_id FROM _prov_batch);
DELETE FROM hfj_resource            WHERE res_id IN (SELECT res_id FROM _prov_batch);

DROP TABLE _prov_batch;

COMMIT;
