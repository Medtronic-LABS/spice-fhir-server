-- UHIS-3089 (epic UHIS-2960) Phase 1 backfill: move 8 identifiers to extensions on EXISTING data.
--
-- Run AFTER fhir-mapper is deployed with FHIR_ATTRIBUTES_PHASE1_ENABLED=true, and AFTER taking a
-- backup of the FHIR database (that backup is the rollback):
--   psql -d <fhir_db> -v base=<HAPI_IDENTIFIER_URL> -f phase1_backfill.sql
--   e.g. -v base=http://spice-uhis.org/identifier
-- Then restart fhirserver. Safe to re-run (only touches resources that still have a Phase-1 identifier).
--
-- What it does, per batch of 5,000 resources (one COMMIT each):
--   * rewrites ONLY the current version's JSON (hfj_res_ver.res_text_vc): Phase-1 identifiers -> extensions;
--   * deletes the matching rows from hfj_spidx_token;
--   * never touches pid / res_ver / res_updated  => no new versions, no _lastUpdated bump (no sync storm).
\set ON_ERROR_STOP on

-- 1. Which identifier moves to which extension
CREATE TABLE IF NOT EXISTS uhis3089_p1_map (
    res_type   text    NOT NULL,
    sys_suffix text    NOT NULL,   -- identifier system = base || sys_suffix
    ext_name   text    NOT NULL,   -- extension url     = base || 'fhir/StructureDefinition/' || ext_name
    is_int     boolean NOT NULL DEFAULT false,
    PRIMARY KEY (res_type, sys_suffix)
);
INSERT INTO uhis3089_p1_map VALUES
    ('Observation',    'type',                     'observation-encounter-type', false),
    ('RelatedPerson',  'village-name',             'village-name',               false),
    ('RelatedPerson',  'updated-at',               'updated-at',                 false),
    ('RelatedPerson',  'marital-status',           'marital-status',             false),
    ('RelatedPerson',  'disability',               'disability',                 false),
    ('ServiceRequest', 'closed-reason',            'closed-reason',              false),
    ('Group',          'updated-at',               'updated-at',                 false),
    ('Group',          'disability-persons-count', 'disability-persons-count',   true)
ON CONFLICT DO NOTHING;

-- 2. JSON transform (same rules as FhirAttributes.migrate in fhir-mapper):
--    first non-blank value per system -> extension (skipped if that extension already exists),
--    all identifiers of the mapped systems removed, empty identifier array dropped.
CREATE OR REPLACE FUNCTION uhis3089_p1_transform(j jsonb, p_rtype text, p_base text)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE
    m record; v text; url text;
    exts jsonb := coalesce(j->'extension', '[]'::jsonb);
    kept jsonb;
BEGIN
    FOR m IN SELECT * FROM uhis3089_p1_map WHERE res_type = p_rtype ORDER BY sys_suffix LOOP
        SELECT i->>'value' INTO v
          FROM jsonb_array_elements(coalesce(j->'identifier', '[]')) WITH ORDINALITY a(i, n)
         WHERE i->>'system' = p_base || m.sys_suffix ORDER BY n LIMIT 1;
        url := p_base || 'fhir/StructureDefinition/' || m.ext_name;
        IF btrim(coalesce(v, '')) <> '' AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(exts) e WHERE e->>'url' = url) THEN
            exts := exts || jsonb_build_array(CASE
                WHEN m.is_int AND v ~ '^\s*-?[0-9]{1,9}\s*$' THEN jsonb_build_object('url', url, 'valueInteger', btrim(v)::int)
                ELSE jsonb_build_object('url', url, 'valueString', v) END);
        END IF;
    END LOOP;
    SELECT jsonb_agg(i ORDER BY n) INTO kept
      FROM jsonb_array_elements(coalesce(j->'identifier', '[]')) WITH ORDINALITY a(i, n)
     WHERE coalesce(i->>'system', '') NOT IN (SELECT p_base || sys_suffix FROM uhis3089_p1_map WHERE res_type = p_rtype);
    j := CASE WHEN kept IS NULL THEN j - 'identifier' ELSE jsonb_set(j, '{identifier}', kept) END;
    IF jsonb_array_length(exts) > 0 THEN j := jsonb_set(j, '{extension}', exts); END IF;
    RETURN j;
END $$;

-- 3. The to-do list
CREATE TABLE IF NOT EXISTS uhis3089_p1_todo (res_id bigint PRIMARY KEY, res_type text, done boolean NOT NULL DEFAULT false);

-- 4. The batched conversion (one COMMIT per batch; row locks keep HAPI writes on the same rows waiting)
CREATE OR REPLACE PROCEDURE uhis3089_p1_run(p_base text, p_batch int DEFAULT 5000)
LANGUAGE plpgsql AS $$
DECLARE ids bigint[]; total bigint := 0;
BEGIN
    -- to-do = resources with a Phase-1 identifier token, plus value-less identifiers HAPI never indexed
    INSERT INTO uhis3089_p1_todo (res_id, res_type)
    SELECT DISTINCT t.res_id, t.res_type FROM hfj_spidx_token t
      JOIN uhis3089_p1_map m ON m.res_type = t.res_type AND t.sp_system = p_base || m.sys_suffix
     WHERE t.sp_name = 'identifier'
    ON CONFLICT DO NOTHING;
    INSERT INTO uhis3089_p1_todo (res_id, res_type)
    SELECT r.res_id, r.res_type FROM hfj_resource r
      JOIN hfj_res_ver v ON v.res_id = r.res_id AND v.partition_id = r.partition_id AND v.res_ver = r.res_ver
     WHERE r.res_deleted_at IS NULL AND r.res_type IN (SELECT res_type FROM uhis3089_p1_map)
       AND EXISTS (SELECT 1 FROM uhis3089_p1_map m WHERE m.res_type = r.res_type
                    AND v.res_text_vc LIKE '%"' || p_base || m.sys_suffix || '"%')
    ON CONFLICT DO NOTHING;
    COMMIT;
    RAISE NOTICE 'to-do: % resources', (SELECT count(*) FROM uhis3089_p1_todo WHERE NOT done);

    LOOP
        SELECT array_agg(res_id) INTO ids
          FROM (SELECT res_id FROM uhis3089_p1_todo WHERE NOT done ORDER BY res_id LIMIT p_batch) x;
        EXIT WHEN ids IS NULL;

        PERFORM 1 FROM hfj_resource WHERE res_id = ANY(ids) FOR UPDATE;

        UPDATE hfj_res_ver v
           SET res_text_vc = uhis3089_p1_transform(v.res_text_vc::jsonb, v.res_type, p_base)::text
          FROM hfj_resource r
         WHERE r.res_id = ANY(ids) AND r.res_deleted_at IS NULL
           AND v.res_id = r.res_id AND v.partition_id = r.partition_id AND v.res_ver = r.res_ver
           AND v.res_text_vc IS NOT NULL;

        DELETE FROM hfj_spidx_token t USING uhis3089_p1_map m
         WHERE t.res_id = ANY(ids) AND t.sp_name = 'identifier'
           AND m.res_type = t.res_type AND t.sp_system = p_base || m.sys_suffix;

        UPDATE uhis3089_p1_todo SET done = true WHERE res_id = ANY(ids);
        total := total + array_length(ids, 1);
        COMMIT;
        RAISE NOTICE '% converted: %', to_char(clock_timestamp(), 'HH24:MI:SS'), total;
    END LOOP;
END $$;

\echo '=== before'
SELECT count(*) AS versions, max(pid) AS max_pid, max(res_updated) AS max_res_updated FROM hfj_res_ver;

CALL uhis3089_p1_run(:'base', 5000);
ANALYZE hfj_spidx_token;
ANALYZE hfj_res_ver;

\echo '=== after: versions / max_pid / max_res_updated must equal "before"'
SELECT count(*) AS versions, max(pid) AS max_pid, max(res_updated) AS max_res_updated FROM hfj_res_ver;
\echo '=== remaining Phase-1 identifier tokens (expect 0 rows)'
SELECT t.res_type, replace(t.sp_system, :'base', '') AS system, count(*)
  FROM hfj_spidx_token t JOIN uhis3089_p1_map m ON m.res_type = t.res_type AND t.sp_system = :'base' || m.sys_suffix
 WHERE t.sp_name = 'identifier' GROUP BY 1, 2;
\echo '=== converted per resource type'
SELECT res_type, count(*) FILTER (WHERE done) AS converted, count(*) FILTER (WHERE NOT done) AS open FROM uhis3089_p1_todo GROUP BY 1 ORDER BY 1;
-- 5. Clean up the helper objects
DROP PROCEDURE uhis3089_p1_run(text, int);
DROP FUNCTION uhis3089_p1_transform(jsonb, text, text);
DROP TABLE uhis3089_p1_todo, uhis3089_p1_map;
\echo 'Done. Restart fhirserver.'
