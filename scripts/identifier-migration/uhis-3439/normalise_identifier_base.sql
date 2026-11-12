-- UHIS-3439: rewrite resources written while HAPI_IDENTIFIER_URL had a trailing slash back to the canonical
-- no-slash base, so identifier systems and extension URLs match prod / report-etl again.
--
--   old (canonical):  http://spice-uhis.org/identifierencounter-type
--   slash (to fix):   http://spice-uhis.org/identifier/encounter-type
--
-- Usage (DRY RUN is the default; nothing is changed):
--   psql -d <fhir_db> -v base=http://spice-uhis.org/identifier -f normalise_identifier_base.sql
-- Real run (after the ConfigMap revert is live and a fhir_db backup exists; the backup is the rollback):
--   psql -d <fhir_db> -v base=http://spice-uhis.org/identifier -v dry_run=0 -f normalise_identifier_base.sql
-- Then run the $reindex calls from README.md: this script fixes the resource JSON only; the token index
-- (hfj_spidx_token) is rebuilt by $reindex because its hash columns cannot be recomputed in SQL.
--
-- Per batch of 5,000 resources (one COMMIT each) it rewrites ONLY the current version's JSON
-- (hfj_res_ver.res_text_vc), replacing every JSON string that starts with <base>/ by <base> (identifier
-- systems AND extension URLs). pid / res_ver / res_updated are never touched => no new versions, no
-- _lastUpdated bump (no sync storm). Safe to re-run: only resources that still contain <base>/ are picked up.
\set ON_ERROR_STOP on
\if :{?dry_run}
\else
  \set dry_run 1
\endif

CREATE TABLE IF NOT EXISTS uhis3439_todo (res_id bigint PRIMARY KEY, res_type text, done boolean NOT NULL DEFAULT false);

CREATE OR REPLACE PROCEDURE uhis3439_run(p_base text, p_batch int DEFAULT 5000)
LANGUAGE plpgsql AS $$
DECLARE ids bigint[]; total bigint := 0;
BEGIN
    LOOP
        SELECT array_agg(res_id) INTO ids
          FROM (SELECT res_id FROM uhis3439_todo WHERE NOT done ORDER BY res_id LIMIT p_batch) x;
        EXIT WHEN ids IS NULL;

        PERFORM 1 FROM hfj_resource WHERE res_id = ANY(ids) FOR UPDATE;  -- concurrent HAPI writes wait

        UPDATE hfj_res_ver v
           SET res_text_vc = replace(v.res_text_vc, '"' || p_base || '/', '"' || p_base)
          FROM hfj_resource r
         WHERE r.res_id = ANY(ids) AND r.res_deleted_at IS NULL
           AND v.res_id = r.res_id AND v.partition_id = r.partition_id AND v.res_ver = r.res_ver
           AND v.res_text_vc IS NOT NULL;

        UPDATE uhis3439_todo SET done = true WHERE res_id = ANY(ids);
        total := total + array_length(ids, 1);
        COMMIT;
        RAISE NOTICE '% rewritten: %', to_char(clock_timestamp(), 'HH24:MI:SS'), total;
    END LOOP;
END $$;

-- To-do = current, non-deleted versions whose JSON still has a slash-form string
INSERT INTO uhis3439_todo (res_id, res_type)
SELECT r.res_id, r.res_type
  FROM hfj_resource r
  JOIN hfj_res_ver v ON v.res_id = r.res_id AND v.partition_id = r.partition_id AND v.res_ver = r.res_ver
 WHERE r.res_deleted_at IS NULL AND v.res_text_vc IS NOT NULL
   AND position('"' || :'base' || '/' IN v.res_text_vc) > 0
ON CONFLICT DO NOTHING;

\echo '=== to rewrite, per resource type'
SELECT res_type, count(*) AS resources FROM uhis3439_todo WHERE NOT done GROUP BY 1 ORDER BY 1;
\echo '=== slash-form token rows whose body is NOT in res_text_vc (LOB): this script skips them, expect 0 rows'
SELECT t.res_type, count(DISTINCT t.res_id) AS resources
  FROM hfj_spidx_token t
  JOIN hfj_resource r ON r.res_id = t.res_id AND r.partition_id = t.partition_id
  JOIN hfj_res_ver v ON v.res_id = r.res_id AND v.partition_id = r.partition_id AND v.res_ver = r.res_ver
 WHERE t.sp_name = 'identifier' AND starts_with(t.sp_system, :'base' || '/') AND v.res_text_vc IS NULL
 GROUP BY 1;

\if :dry_run
  \echo 'DRY RUN: nothing changed. Re-run with -v dry_run=0 to rewrite.'
  DROP PROCEDURE uhis3439_run(text, int);
  DROP TABLE uhis3439_todo;
  \quit
\endif

\echo '=== before'
SELECT count(*) AS versions, max(pid) AS max_pid, max(res_updated) AS max_res_updated FROM hfj_res_ver;

CALL uhis3439_run(:'base', 5000);
ANALYZE hfj_res_ver;

\echo '=== after: versions / max_pid / max_res_updated must equal "before"'
SELECT count(*) AS versions, max(pid) AS max_pid, max(res_updated) AS max_res_updated FROM hfj_res_ver;
\echo '=== current bodies still holding a slash-form string (expect 0)'
SELECT count(*) AS remaining
  FROM hfj_resource r
  JOIN hfj_res_ver v ON v.res_id = r.res_id AND v.partition_id = r.partition_id AND v.res_ver = r.res_ver
 WHERE r.res_deleted_at IS NULL AND position('"' || :'base' || '/' IN v.res_text_vc) > 0;
\echo '=== rewritten per resource type (run $reindex for these types)'
SELECT res_type, count(*) FILTER (WHERE done) AS rewritten, count(*) FILTER (WHERE NOT done) AS open
  FROM uhis3439_todo GROUP BY 1 ORDER BY 1;

DROP PROCEDURE uhis3439_run(text, int);
DROP TABLE uhis3439_todo;
\echo 'Done. Now run $reindex (README.md), then restart fhirserver and VACUUM ANALYZE hfj_spidx_token; hfj_res_ver;'
