-- UHIS-2964 (epic UHIS-2960) Phase 2 backfill: move 9 Group/RelatedPerson identifiers to extensions on
-- EXISTING data.
--
-- Runs ONE DISTRICT (HAPI partition_id = district BBS code) at a time; all other partitions are untouched.
-- Run AFTER the report ETL that reads both shapes is live, AFTER fhir-mapper is deployed with
-- FHIR_ATTRIBUTES_PHASE2_ENABLED=true, and AFTER taking a backup of the FHIR database (that backup is the
-- rollback).
--
-- DRY RUN is the default; nothing is changed:
--   psql -d <fhir_db> -v base=<HAPI_IDENTIFIER_URL> -v part=<partition_id> -f phase2_backfill.sql
--   e.g. -v base=http://spice-uhis.org/identifier -v part=52     (52 = Lalmonirhat)
--   list partitions: select part_id, part_name from hfj_partition order by 1;
-- Real run:
--   psql ... -v base=... -v part=... -v dry_run=0 -f phase2_backfill.sql
-- Batch size is 5000; pass -v batch=1000 (for example) to hold row locks for less time.
-- Only partitioned databases are handled: rows with partition_id NULL are never selected.
-- Then restart fhirserver. Safe to re-run (only touches resources that still have a Phase-2 identifier).
--
-- What a real run does, per batch of resources (one COMMIT each):
--   * rewrites ONLY the current version's JSON (hfj_res_ver.res_text_vc): Phase-2 identifiers -> extensions;
--   * deletes the matching rows from hfj_spidx_token, only for the resources whose JSON it rewrote;
--   * never touches pid / res_ver / res_updated  => no new versions, no _lastUpdated bump (no sync storm).
--
-- All helper objects are temporary (schema pg_temp): no CREATE privilege on public is needed, nothing is left
-- behind if the script fails, and two sessions cannot clash. Connect directly, not through a
-- transaction-pooling pgbouncer.
\set ON_ERROR_STOP on
\if :{?part}
\else
  \echo 'ERROR: pass -v part=<partition_id>'
  \quit
\endif
\if :{?base}
\else
  \echo 'ERROR: pass -v base=<HAPI_IDENTIFIER_URL>'
  \quit
\endif
\if :{?batch}
\else
  \set batch 5000
\endif
\if :{?dry_run}
\else
  \set dry_run 1
\endif

-- 1. Which identifier moves to which extension. Must match fhir-mapper FhirAttribute.
CREATE TEMP TABLE uhis2964_p2_map (
    res_type   text NOT NULL,
    sys_suffix text NOT NULL,   -- identifier system = base || sys_suffix
    ext_name   text NOT NULL,   -- extension url     = base || 'fhir/StructureDefinition/' || ext_name
    value_type text NOT NULL CHECK (value_type IN ('string', 'integer', 'decimal', 'boolean')),
    PRIMARY KEY (res_type, sys_suffix)
);
INSERT INTO uhis2964_p2_map VALUES
    ('RelatedPerson', 'created-at',                'created-at',                'string'),
    ('RelatedPerson', 'modified-time',             'modified-time',             'string'),
    ('RelatedPerson', 'is-household-head',         'is-household-head',         'boolean'),
    ('RelatedPerson', 'household-reference-id',    'household-reference-id',    'string'),
    ('Group',         'created-at',                'created-at',                'string'),
    ('Group',         'modified-time',             'modified-time',             'string'),
    ('Group',         'household-type',            'household-type',            'string'),
    ('Group',         'monthly-income',            'monthly-income',            'decimal'),
    ('Group',         'household-head-occupation', 'household-head-occupation', 'string');

-- 2. JSON transform (same rules as FhirAttributes.migrate in fhir-mapper):
--    one non-blank value per system (first on a Group, last on a RelatedPerson) -> extension (skipped if that extension already exists),
--    all identifiers of the mapped systems removed, empty identifier array dropped.
--    A value that does not parse for its type is kept as valueString, as the mapper does.
CREATE FUNCTION pg_temp.uhis2964_p2_transform(j jsonb, p_rtype text, p_base text)
RETURNS jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE
    m record; v text; t text; url text; ext jsonb;
    exts jsonb := coalesce(j->'extension', '[]'::jsonb);
    kept jsonb;
BEGIN
    FOR m IN SELECT * FROM uhis2964_p2_map WHERE res_type = p_rtype ORDER BY sys_suffix LOOP
        SELECT i->>'value' INTO v
          FROM jsonb_array_elements(coalesce(j->'identifier', '[]')) WITH ORDINALITY a(i, n)
         WHERE i->>'system' = p_base || m.sys_suffix
           AND btrim(coalesce(i->>'value', ''), E' \t\r\n\f') <> ''
         ORDER BY CASE WHEN p_rtype = 'Group' THEN n ELSE -n END LIMIT 1;
        t := btrim(coalesce(v, ''), E' \t\r\n\f');
        url := p_base || 'fhir/StructureDefinition/' || m.ext_name;
        IF t <> '' AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(exts) e WHERE e->>'url' = url) THEN
            ext := NULL;
            IF m.value_type = 'integer' AND t ~ '^[+-]?[0-9]{1,9}$' THEN
                ext := jsonb_build_object('url', url, 'valueInteger', t::int);
            ELSIF m.value_type = 'decimal' AND t ~ '^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)([eE][+-]?[0-9]{1,3})?$' THEN
                ext := jsonb_build_object('url', url, 'valueDecimal', t::numeric);
            ELSIF m.value_type = 'boolean' AND lower(t) IN ('true', 'false') THEN
                ext := jsonb_build_object('url', url, 'valueBoolean', lower(t)::boolean);
            END IF;
            exts := exts || jsonb_build_array(coalesce(ext, jsonb_build_object('url', url, 'valueString', v)));
        END IF;
    END LOOP;
    SELECT jsonb_agg(i ORDER BY n) INTO kept
      FROM jsonb_array_elements(coalesce(j->'identifier', '[]')) WITH ORDINALITY a(i, n)
     WHERE coalesce(i->>'system', '') NOT IN (SELECT p_base || sys_suffix FROM uhis2964_p2_map WHERE res_type = p_rtype);
    j := CASE WHEN kept IS NULL THEN j - 'identifier' ELSE jsonb_set(j, '{identifier}', kept) END;
    IF jsonb_array_length(exts) > 0 THEN j := jsonb_set(j, '{extension}', exts); END IF;
    RETURN j;
END $$;

-- 3. The to-do list, and the resources this script cannot rewrite
CREATE TEMP TABLE uhis2964_p2_todo (res_id bigint PRIMARY KEY, res_type text NOT NULL, done boolean NOT NULL DEFAULT false);
CREATE TEMP TABLE uhis2964_p2_skipped (res_id bigint PRIMARY KEY, res_type text NOT NULL, reason text NOT NULL);

-- Systems that occur more than once on a resource, or with a blank value (reported by the dry run)
CREATE TEMP TABLE uhis2964_p2_dups (
    res_id bigint, sys_suffix text, res_type text NOT NULL,
    repeated boolean NOT NULL, differs boolean NOT NULL, has_blank boolean NOT NULL,
    PRIMARY KEY (res_id, sys_suffix)
);

CREATE PROCEDURE pg_temp.uhis2964_p2_find(p_base text, p_part int, p_batch int)
LANGUAGE plpgsql AS $$
DECLARE ids bigint[]; last_id bigint := -9223372036854775808;
BEGIN
    -- resources with a Phase-2 identifier token
    INSERT INTO uhis2964_p2_todo (res_id, res_type)
    SELECT DISTINCT t.res_id, t.res_type FROM hfj_spidx_token t
      JOIN uhis2964_p2_map m ON m.res_type = t.res_type AND t.sp_system = p_base || m.sys_suffix
     WHERE t.sp_name = 'identifier' AND t.partition_id = p_part
    ON CONFLICT DO NOTHING;
    COMMIT;

    -- Plus value-less identifiers, which HAPI never indexes: look at the JSON. Walk the district by res_id,
    -- one batch of current versions at a time, so temp-file use is bounded by the batch and does not depend
    -- on planner settings (phase1-temp-file-limit.md). The same walk finds bodies that cannot be rewritten.
    LOOP
        SELECT array_agg(res_id ORDER BY res_id) INTO ids
          FROM (SELECT res_id FROM hfj_resource
                 WHERE partition_id = p_part AND res_id > last_id AND res_deleted_at IS NULL
                   AND res_type IN ('Group', 'RelatedPerson')
                 ORDER BY res_id LIMIT p_batch) x;
        EXIT WHEN ids IS NULL;
        last_id := ids[array_length(ids, 1)];

        WITH current_body AS MATERIALIZED (
            SELECT r.res_id, r.res_type, v.res_id AS ver_res_id, v.res_text_vc
              FROM hfj_resource r
              LEFT JOIN hfj_res_ver v ON v.res_id = r.res_id AND v.partition_id = r.partition_id
                                     AND v.res_ver = r.res_ver AND v.partition_id = p_part AND v.res_id = ANY(ids)
             WHERE r.partition_id = p_part AND r.res_id = ANY(ids)
        ), skipped AS (
            INSERT INTO uhis2964_p2_skipped (res_id, res_type, reason)
            SELECT res_id, res_type,
                   CASE WHEN ver_res_id IS NULL THEN 'no current version row' ELSE 'body not in res_text_vc' END
              FROM current_body WHERE res_text_vc IS NULL
        ), dups AS (
            INSERT INTO uhis2964_p2_dups (res_id, sys_suffix, res_type, repeated, differs, has_blank)
            SELECT c.res_id, m.sys_suffix, c.res_type,
                   count(*) > 1, count(DISTINCT x.val) FILTER (WHERE x.val <> '') > 1, bool_or(x.val = '')
              FROM current_body c
             CROSS JOIN LATERAL jsonb_array_elements(c.res_text_vc::jsonb->'identifier') i
              JOIN uhis2964_p2_map m ON m.res_type = c.res_type AND i->>'system' = p_base || m.sys_suffix
             CROSS JOIN LATERAL (SELECT btrim(coalesce(i->>'value', ''), E' \t\r\n\f') AS val) x
             WHERE c.res_text_vc IS NOT NULL
             GROUP BY c.res_id, m.sys_suffix, c.res_type
            HAVING count(*) > 1 OR bool_or(x.val = '')
            ON CONFLICT DO NOTHING
        )
        INSERT INTO uhis2964_p2_todo (res_id, res_type)
        SELECT c.res_id, c.res_type FROM current_body c
         WHERE EXISTS (SELECT 1 FROM uhis2964_p2_map m WHERE m.res_type = c.res_type
                        AND position('"' || p_base || m.sys_suffix || '"' IN c.res_text_vc) > 0)
        ON CONFLICT DO NOTHING;
        COMMIT;
    END LOOP;

    DELETE FROM uhis2964_p2_todo t USING uhis2964_p2_skipped s WHERE s.res_id = t.res_id;
    COMMIT;
END $$;

-- 4. The batched conversion (one COMMIT per batch; row locks keep HAPI writes on the same rows waiting)
CREATE PROCEDURE pg_temp.uhis2964_p2_run(p_base text, p_part int, p_batch int)
LANGUAGE plpgsql AS $$
DECLARE ids bigint[]; rewritten bigint[]; total bigint := 0;
BEGIN
    LOOP
        SELECT array_agg(res_id) INTO ids
          FROM (SELECT res_id FROM uhis2964_p2_todo WHERE NOT done ORDER BY res_id LIMIT p_batch) x;
        EXIT WHEN ids IS NULL;

        PERFORM 1 FROM hfj_resource WHERE partition_id = p_part AND res_id = ANY(ids) FOR UPDATE;

        WITH updated AS (
            UPDATE hfj_res_ver v
               SET res_text_vc = pg_temp.uhis2964_p2_transform(v.res_text_vc::jsonb, v.res_type, p_base)::text
              FROM hfj_resource r
             WHERE r.partition_id = p_part AND r.res_id = ANY(ids) AND r.res_deleted_at IS NULL
               AND v.res_id = r.res_id AND v.partition_id = r.partition_id AND v.res_ver = r.res_ver
               AND v.partition_id = p_part AND v.res_id = ANY(ids)
               AND v.res_text_vc IS NOT NULL
         RETURNING v.res_id
        )
        SELECT array_agg(res_id) INTO rewritten FROM updated;

        DELETE FROM hfj_spidx_token t USING uhis2964_p2_map m
         WHERE t.partition_id = p_part AND t.res_id = ANY(rewritten) AND t.sp_name = 'identifier'
           AND m.res_type = t.res_type AND t.sp_system = p_base || m.sys_suffix;

        UPDATE uhis2964_p2_todo SET done = true WHERE res_id = ANY(ids);
        total := total + coalesce(array_length(rewritten, 1), 0);
        COMMIT;
        RAISE NOTICE '% converted: %', to_char(clock_timestamp(), 'HH24:MI:SS'), total;
    END LOOP;
END $$;

\echo '=== finding resources to convert (partition ' :part ')'
CALL pg_temp.uhis2964_p2_find(:'base', :part, :batch);

\echo '=== to convert, per resource type'
SELECT res_type, count(*) AS resources FROM uhis2964_p2_todo GROUP BY 1 ORDER BY 1;
\echo '=== CANNOT be converted by this script (left untouched, tokens kept)'
SELECT res_type, reason, count(*) AS resources FROM uhis2964_p2_skipped GROUP BY 1, 2 ORDER BY 1, 2;
\echo '=== identifiers repeated or blank on one resource (kept: first non-blank on Group, last on RelatedPerson; all blank = dropped)'
SELECT res_type, sys_suffix AS system,
       count(*) FILTER (WHERE repeated)  AS more_than_once,
       count(*) FILTER (WHERE differs)   AS values_differ,
       count(*) FILTER (WHERE has_blank) AS with_blank_value
  FROM uhis2964_p2_dups GROUP BY 1, 2 ORDER BY 1, 2;
\echo '=== identifier tokens of the 9 Phase-2 attributes'
SELECT t.res_type, replace(t.sp_system, :'base', '') AS system, count(*) AS token_rows
  FROM hfj_spidx_token t JOIN uhis2964_p2_map m ON m.res_type = t.res_type AND t.sp_system = :'base' || m.sys_suffix
 WHERE t.sp_name = 'identifier' AND t.partition_id = :part GROUP BY 1, 2 ORDER BY 1, 2;
\echo '=== hfj_spidx_token: rows in this partition, size of the whole table with indexes'
SELECT (SELECT count(*) FROM hfj_spidx_token WHERE partition_id = :part) AS partition_token_rows,
       (SELECT pg_size_pretty(coalesce(sum(pg_total_relation_size(relid)), pg_total_relation_size('hfj_spidx_token')))
          FROM pg_partition_tree('hfj_spidx_token')) AS table_size;

\if :dry_run
  \echo 'DRY RUN: nothing changed. Re-run with -v dry_run=0 to convert.'
  \quit
\endif

\echo '=== before (partition ' :part ')'
SELECT count(*) AS versions, max(pid) AS max_pid, max(res_updated) AS max_res_updated FROM hfj_res_ver WHERE partition_id = :part;

CALL pg_temp.uhis2964_p2_run(:'base', :part, :batch);
ANALYZE hfj_spidx_token;
ANALYZE hfj_res_ver;

\echo '=== after: versions / max_pid / max_res_updated must equal "before"'
SELECT count(*) AS versions, max(pid) AS max_pid, max(res_updated) AS max_res_updated FROM hfj_res_ver WHERE partition_id = :part;
\echo '=== remaining Phase-2 identifier tokens, excluding the resources listed as CANNOT (expect 0 rows)'
SELECT t.res_type, replace(t.sp_system, :'base', '') AS system, count(*)
  FROM hfj_spidx_token t JOIN uhis2964_p2_map m ON m.res_type = t.res_type AND t.sp_system = :'base' || m.sys_suffix
 WHERE t.sp_name = 'identifier' AND t.partition_id = :part
   AND NOT EXISTS (SELECT 1 FROM uhis2964_p2_skipped s WHERE s.res_id = t.res_id)
 GROUP BY 1, 2;
\echo '=== hfj_spidx_token after (size shrinks only after VACUUM / REINDEX)'
SELECT (SELECT count(*) FROM hfj_spidx_token WHERE partition_id = :part) AS partition_token_rows,
       (SELECT pg_size_pretty(coalesce(sum(pg_total_relation_size(relid)), pg_total_relation_size('hfj_spidx_token')))
          FROM pg_partition_tree('hfj_spidx_token')) AS table_size;
\echo '=== converted per resource type'
SELECT res_type, count(*) FILTER (WHERE done) AS processed, count(*) FILTER (WHERE NOT done) AS open
  FROM uhis2964_p2_todo GROUP BY 1 ORDER BY 1;
\echo 'Done partition ' :part '. Repeat for the next district; restart fhirserver after the last one.'
