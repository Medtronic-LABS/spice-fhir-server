-- ============================================================================
-- UHIS-1883 / UHIS-1882 : Enable HAPI FHIR DB Partition Mode (logical layer)
-- ----------------------------------------------------------------------------
-- Converts the non-partition-mode schema created by V1 into the composite-PK
-- ("database partition mode") schema HAPI 8.10 boots `validate`-clean against.
-- Proven in the UHIS-1878 spike Phase B on an 8GB / 1.25M-resource prod copy.
--
-- Works on both fresh and populated DBs:
--   * fresh (new deploy / local): V1 built empty single-PK tables -> backfills
--     touch 0 rows, PK/FK surgery is instant.
--   * populated (prod in-place): backfill rewrites each big table once (needs a
--     maintenance window + ~2x disk); no reload required.
--
-- partition_id scheme (UHIS-1882 decision 1): partition_id = uhis_db.district.code
-- (BBS code) cast to int. Shared/reference resource types -> 0 (default partition);
-- all clinical resources -> the single district currently loaded, LALMONIRHAT = 52.
-- Every environment holds exactly one district today, so the historical backfill is
-- a blanket assignment rather than a per-resource reference trace.
--
-- Location is deliberately excluded from the shared/reference list below: every
-- Location fhir-mapper creates (household address, assessment/encounter GPS) belongs
-- to exactly one district, so it backfills as clinical data like Patient/Group/Encounter,
-- matching SharedTypeDefaultPartitionInterceptor (fhir-server) and
-- FhirPartitionConstants.MASTER_DATA_RESOURCE_TYPES (fhir-mapper).
--
-- Postgres-only (composite PKs / catalog surgery). The H2 unit-test profile disables
-- Flyway and runs classic mode; partition mode is covered by a Postgres Testcontainers IT.
-- Flyway runs this in a single transaction (Postgres transactional DDL).
-- ============================================================================

-- A. 8.8 -> 8.10 column drift (only these deltas; makes `validate` pass) -----------
ALTER TABLE hfj_idx_cmb_tok_nu ADD COLUMN IF NOT EXISTS date_ordinal integer;
ALTER TABLE hfj_resource       ALTER COLUMN sp_index_status TYPE smallint USING sp_index_status::smallint;
ALTER TABLE trm_concept        ALTER COLUMN index_status    TYPE smallint USING index_status::smallint;
ALTER TABLE bt2_work_chunk     ADD COLUMN IF NOT EXISTS last_heartbeat timestamp(6) with time zone;

-- A2. partition-companion columns the composite PKs/FKs need. Existing prod DBs already
-- have these (added over time by hbm2ddl=update), but a fresh DB built from the static V1
-- dump does not -> add them idempotently so the migration works on both. Integer, nullable
-- (nullable is fine: a composite FK with any NULL component is simply not enforced).
ALTER TABLE hfj_res_search_url  ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE hfj_res_link        ADD COLUMN IF NOT EXISTS target_res_partition_id integer;
ALTER TABLE mpi_link            ADD COLUMN IF NOT EXISTS golden_resource_partition_id integer;
ALTER TABLE mpi_link            ADD COLUMN IF NOT EXISTS person_partition_id integer;
ALTER TABLE mpi_link            ADD COLUMN IF NOT EXISTS target_partition_id integer;
ALTER TABLE npm_package_ver     ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE npm_package_ver_res ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_codesystem      ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_codesystem_ver  ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_concept_map     ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_valueset        ADD COLUMN IF NOT EXISTS partition_id integer;

-- B. Backfill partition_id: shared conformance types -> 0 (default), clinical -> 52 -
UPDATE hfj_resource
SET partition_id = CASE
    WHEN res_type IN (
        'Practitioner','PractitionerRole','Organization','HealthcareService',
        'CodeSystem','ValueSet','ConceptMap','NamingSystem','StructureDefinition','StructureMap',
        'SearchParameter','OperationDefinition','CompartmentDefinition','CapabilityStatement',
        'TerminologyCapabilities','ImplementationGuide'
    ) THEN 0
    ELSE 52
END
WHERE partition_id IS NULL;

-- Dependent tables inherit the owning resource's partition (defensive: covers any rows,
-- not just the ones populated in the spike's prod copy).
UPDATE hfj_res_ver          v SET partition_id = r.partition_id FROM hfj_resource r WHERE v.res_id = r.res_id            AND v.partition_id IS NULL;
UPDATE hfj_res_ver_prov     p SET partition_id = r.partition_id FROM hfj_resource r WHERE p.res_pid = r.res_id           AND p.partition_id IS NULL;
UPDATE hfj_res_link         l SET partition_id = r.partition_id FROM hfj_resource r WHERE l.src_resource_id = r.res_id    AND l.partition_id IS NULL;
UPDATE hfj_res_link         l SET target_res_partition_id = r.partition_id FROM hfj_resource r WHERE l.target_resource_id = r.res_id AND l.target_res_partition_id IS NULL;
UPDATE hfj_res_tag          t SET partition_id = r.partition_id FROM hfj_resource r WHERE t.res_id = r.res_id            AND t.partition_id IS NULL;
UPDATE hfj_res_param_present p SET partition_id = r.partition_id FROM hfj_resource r WHERE p.res_id = r.res_id           AND p.partition_id IS NULL;
UPDATE hfj_idx_cmb_tok_nu   i SET partition_id = r.partition_id FROM hfj_resource r WHERE i.res_id = r.res_id            AND i.partition_id IS NULL;
UPDATE hfj_idx_cmp_string_uniq i SET partition_id = r.partition_id FROM hfj_resource r WHERE i.res_id = r.res_id         AND i.partition_id IS NULL;
UPDATE hfj_history_tag      h SET partition_id = v.partition_id FROM hfj_res_ver v WHERE h.res_ver_pid = v.pid           AND h.partition_id IS NULL;
UPDATE hfj_spidx_coords         s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
UPDATE hfj_spidx_date           s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
UPDATE hfj_spidx_number         s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
UPDATE hfj_spidx_quantity       s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
UPDATE hfj_spidx_quantity_nrml  s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
UPDATE hfj_spidx_string         s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
UPDATE hfj_spidx_token          s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
UPDATE hfj_spidx_uri            s SET partition_id = r.partition_id FROM hfj_resource r WHERE s.res_id = r.res_id AND s.partition_id IS NULL;
-- Search-URL cache is transient and has no clean resource link -> default partition.
UPDATE hfj_res_search_url SET partition_id = 0 WHERE partition_id IS NULL;
-- MDM link + NPM package companion partitions (both empty in our deployments; defensive).
UPDATE mpi_link m SET golden_resource_partition_id = r.partition_id FROM hfj_resource r WHERE m.golden_resource_pid = r.res_id AND m.golden_resource_partition_id IS NULL;
UPDATE mpi_link m SET person_partition_id          = r.partition_id FROM hfj_resource r WHERE m.person_pid = r.res_id          AND m.person_partition_id IS NULL;
UPDATE mpi_link m SET target_partition_id          = r.partition_id FROM hfj_resource r WHERE m.target_pid = r.res_id          AND m.target_partition_id IS NULL;
UPDATE npm_package_ver     n SET partition_id = r.partition_id FROM hfj_resource r WHERE n.binary_res_id = r.res_id AND n.partition_id IS NULL;
UPDATE npm_package_ver_res n SET partition_id = r.partition_id FROM hfj_resource r WHERE n.binary_res_id = r.res_id AND n.partition_id IS NULL;
-- Terminology tables carry shared CodeSystem/ValueSet/ConceptMap resources (-> partition 0).
UPDATE trm_codesystem     x SET partition_id = r.partition_id FROM hfj_resource r WHERE x.res_id = r.res_id AND x.partition_id IS NULL;
UPDATE trm_codesystem_ver x SET partition_id = r.partition_id FROM hfj_resource r WHERE x.res_id = r.res_id AND x.partition_id IS NULL;
UPDATE trm_concept_map    x SET partition_id = r.partition_id FROM hfj_resource r WHERE x.res_id = r.res_id AND x.partition_id IS NULL;
UPDATE trm_valueset       x SET partition_id = r.partition_id FROM hfj_resource r WHERE x.res_id = r.res_id AND x.partition_id IS NULL;

-- C. Drop every FK referencing hfj_resource / hfj_res_ver (they block the PK change) -
ALTER TABLE hfj_forced_id           DROP CONSTRAINT IF EXISTS fk_forcedid_resource;
ALTER TABLE hfj_idx_cmb_tok_nu      DROP CONSTRAINT IF EXISTS fk_idxcmbtoknu_res_id;
ALTER TABLE hfj_idx_cmp_string_uniq DROP CONSTRAINT IF EXISTS fk_idxcmpstruniq_res_id;
ALTER TABLE hfj_res_link            DROP CONSTRAINT IF EXISTS fk_reslink_source;
ALTER TABLE hfj_res_link            DROP CONSTRAINT IF EXISTS fk_reslink_target;
ALTER TABLE hfj_res_param_present   DROP CONSTRAINT IF EXISTS fk_resparmpres_resid;
ALTER TABLE hfj_res_tag             DROP CONSTRAINT IF EXISTS fk_restag_resource;
ALTER TABLE hfj_res_ver             DROP CONSTRAINT IF EXISTS fk_resource_history_resource;
ALTER TABLE hfj_res_ver_prov        DROP CONSTRAINT IF EXISTS fk_resverprov_res_pid;
ALTER TABLE hfj_res_ver_prov        DROP CONSTRAINT IF EXISTS fk_resverprov_resver_pid;
ALTER TABLE hfj_history_tag         DROP CONSTRAINT IF EXISTS fk_historytag_history;
ALTER TABLE hfj_subscription_stats  DROP CONSTRAINT IF EXISTS fk_subsc_resource_id;
ALTER TABLE mpi_link                DROP CONSTRAINT IF EXISTS fk_empi_link_golden_resource;
ALTER TABLE mpi_link                DROP CONSTRAINT IF EXISTS fk_empi_link_person;
ALTER TABLE mpi_link                DROP CONSTRAINT IF EXISTS fk_empi_link_target;
ALTER TABLE npm_package_ver         DROP CONSTRAINT IF EXISTS fk_npm_pkv_resid;
ALTER TABLE npm_package_ver_res     DROP CONSTRAINT IF EXISTS fk_npm_pkvr_resid;
ALTER TABLE trm_codesystem          DROP CONSTRAINT IF EXISTS fk_trmcodesystem_res;
ALTER TABLE trm_codesystem_ver      DROP CONSTRAINT IF EXISTS fk_codesysver_res_id;
ALTER TABLE trm_concept_map         DROP CONSTRAINT IF EXISTS fk_trmconceptmap_res;
ALTER TABLE trm_valueset            DROP CONSTRAINT IF EXISTS fk_trmvalueset_res;
ALTER TABLE hfj_spidx_coords        DROP CONSTRAINT IF EXISTS fkc97mpk37okwu8qvtceg2nh9vn;
ALTER TABLE hfj_spidx_date          DROP CONSTRAINT IF EXISTS fk_sp_date_res;
ALTER TABLE hfj_spidx_number        DROP CONSTRAINT IF EXISTS fk_sp_number_res;
ALTER TABLE hfj_spidx_quantity      DROP CONSTRAINT IF EXISTS fk_sp_quantity_res;
ALTER TABLE hfj_spidx_quantity_nrml DROP CONSTRAINT IF EXISTS fk_sp_quantitynm_res;
ALTER TABLE hfj_spidx_string        DROP CONSTRAINT IF EXISTS fk_spidxstr_resource;
ALTER TABLE hfj_spidx_token         DROP CONSTRAINT IF EXISTS fk_sp_token_res;
ALTER TABLE hfj_spidx_uri           DROP CONSTRAINT IF EXISTS fkgxsreutymmfjuwdswv3y887do;

-- D. Drop the single-column PKs on the 19 fold tables ------------------------------
ALTER TABLE hfj_resource            DROP CONSTRAINT IF EXISTS hfj_resource_pkey;
ALTER TABLE hfj_res_ver             DROP CONSTRAINT IF EXISTS hfj_res_ver_pkey;
ALTER TABLE hfj_res_ver_prov        DROP CONSTRAINT IF EXISTS hfj_res_ver_prov_pkey;
ALTER TABLE hfj_res_link            DROP CONSTRAINT IF EXISTS hfj_res_link_pkey;
ALTER TABLE hfj_res_param_present   DROP CONSTRAINT IF EXISTS hfj_res_param_present_pkey;
ALTER TABLE hfj_res_tag             DROP CONSTRAINT IF EXISTS hfj_res_tag_pkey;
ALTER TABLE hfj_history_tag         DROP CONSTRAINT IF EXISTS hfj_history_tag_pkey;
ALTER TABLE hfj_forced_id           DROP CONSTRAINT IF EXISTS hfj_forced_id_pkey;
ALTER TABLE hfj_idx_cmb_tok_nu      DROP CONSTRAINT IF EXISTS hfj_idx_cmb_tok_nu_pkey;
ALTER TABLE hfj_idx_cmp_string_uniq DROP CONSTRAINT IF EXISTS hfj_idx_cmp_string_uniq_pkey;
ALTER TABLE hfj_res_search_url      DROP CONSTRAINT IF EXISTS hfj_res_search_url_pkey;
ALTER TABLE hfj_spidx_coords        DROP CONSTRAINT IF EXISTS hfj_spidx_coords_pkey;
ALTER TABLE hfj_spidx_date          DROP CONSTRAINT IF EXISTS hfj_spidx_date_pkey;
ALTER TABLE hfj_spidx_number        DROP CONSTRAINT IF EXISTS hfj_spidx_number_pkey;
ALTER TABLE hfj_spidx_quantity      DROP CONSTRAINT IF EXISTS hfj_spidx_quantity_pkey;
ALTER TABLE hfj_spidx_quantity_nrml DROP CONSTRAINT IF EXISTS hfj_spidx_quantity_nrml_pkey;
ALTER TABLE hfj_spidx_string        DROP CONSTRAINT IF EXISTS hfj_spidx_string_pkey;
ALTER TABLE hfj_spidx_token         DROP CONSTRAINT IF EXISTS hfj_spidx_token_pkey;
ALTER TABLE hfj_spidx_uri           DROP CONSTRAINT IF EXISTS hfj_spidx_uri_pkey;

-- E. Add composite PKs (partition_id folded in) -- parents first -------------------
ALTER TABLE hfj_resource            ADD CONSTRAINT hfj_resource_pkey            PRIMARY KEY (res_id, partition_id);
ALTER TABLE hfj_res_ver             ADD CONSTRAINT hfj_res_ver_pkey             PRIMARY KEY (partition_id, pid);
ALTER TABLE hfj_res_ver_prov        ADD CONSTRAINT hfj_res_ver_prov_pkey        PRIMARY KEY (res_ver_pid, partition_id);
ALTER TABLE hfj_res_link            ADD CONSTRAINT hfj_res_link_pkey            PRIMARY KEY (pid, partition_id);
ALTER TABLE hfj_res_param_present   ADD CONSTRAINT hfj_res_param_present_pkey   PRIMARY KEY (pid, partition_id);
ALTER TABLE hfj_res_tag             ADD CONSTRAINT hfj_res_tag_pkey             PRIMARY KEY (pid, partition_id);
ALTER TABLE hfj_history_tag         ADD CONSTRAINT hfj_history_tag_pkey         PRIMARY KEY (pid, partition_id);
ALTER TABLE hfj_forced_id           ADD CONSTRAINT hfj_forced_id_pkey           PRIMARY KEY (pid, partition_id);
ALTER TABLE hfj_idx_cmb_tok_nu      ADD CONSTRAINT hfj_idx_cmb_tok_nu_pkey      PRIMARY KEY (pid, partition_id);
ALTER TABLE hfj_idx_cmp_string_uniq ADD CONSTRAINT hfj_idx_cmp_string_uniq_pkey PRIMARY KEY (pid, partition_id);
ALTER TABLE hfj_res_search_url      ADD CONSTRAINT hfj_res_search_url_pkey      PRIMARY KEY (res_search_url, partition_id);
ALTER TABLE hfj_spidx_coords        ADD CONSTRAINT hfj_spidx_coords_pkey        PRIMARY KEY (sp_id, partition_id);
ALTER TABLE hfj_spidx_date          ADD CONSTRAINT hfj_spidx_date_pkey          PRIMARY KEY (sp_id, partition_id);
ALTER TABLE hfj_spidx_number        ADD CONSTRAINT hfj_spidx_number_pkey        PRIMARY KEY (sp_id, partition_id);
ALTER TABLE hfj_spidx_quantity      ADD CONSTRAINT hfj_spidx_quantity_pkey      PRIMARY KEY (sp_id, partition_id);
ALTER TABLE hfj_spidx_quantity_nrml ADD CONSTRAINT hfj_spidx_quantity_nrml_pkey PRIMARY KEY (sp_id, partition_id);
ALTER TABLE hfj_spidx_string        ADD CONSTRAINT hfj_spidx_string_pkey        PRIMARY KEY (sp_id, partition_id);
ALTER TABLE hfj_spidx_token         ADD CONSTRAINT hfj_spidx_token_pkey         PRIMARY KEY (sp_id, partition_id);
ALTER TABLE hfj_spidx_uri           ADD CONSTRAINT hfj_spidx_uri_pkey           PRIMARY KEY (sp_id, partition_id);

-- E2. Non-PK UNIQUE indexes must also include the partition key: partition-scoped
-- uniqueness in DB partition mode, and a hard prerequisite for native LIST partitioning
-- (Postgres rejects a partitioned table whose unique index omits the partition column).
-- Existing prod indexes already include partition_id (added over time by hbm2ddl); recreate
-- only the stale V1-style ones so prod stays untouched.
DO $$
DECLARE
    r record;
    fix record;
BEGIN
    FOR fix IN
        SELECT * FROM (VALUES
            ('idx_res_type_fhir_id', 'hfj_resource', 'hfj_resource (res_type, fhir_id, partition_id)'),
            ('idx_resver_id_ver',    'hfj_res_ver',  'hfj_res_ver (res_id, res_ver, partition_id)')
        ) AS v(idx_name, tbl, new_def)
    LOOP
        -- skip if the index already includes partition_id (existing prod DBs)
        IF EXISTS (
            SELECT 1 FROM pg_index ix
            JOIN pg_class i ON i.oid = ix.indexrelid
            JOIN pg_attribute a ON a.attrelid = ix.indrelid AND a.attname = 'partition_id' AND a.attnum = ANY (ix.indkey)
            WHERE i.relname = fix.idx_name) THEN
            CONTINUE;
        END IF;
        -- drop whichever backs it (unique constraint or bare unique index), then recreate with partition_id
        IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = fix.idx_name AND conrelid = fix.tbl::regclass) THEN
            EXECUTE format('ALTER TABLE %I DROP CONSTRAINT %I', fix.tbl, fix.idx_name);
        ELSE
            EXECUTE format('DROP INDEX IF EXISTS %I', fix.idx_name);
        END IF;
        EXECUTE format('CREATE UNIQUE INDEX %I ON %s', fix.idx_name, fix.new_def);
    END LOOP;
END $$;

-- F. Re-add partition-aware composite FKs, NOT VALID -------------------------------
-- On a populated DB (prod in-place), a plain ADD CONSTRAINT here validates every row of
-- what are often the largest tables in the store. NOT VALID skips that scan (metadata-only)
-- so it doesn't scale with table size; PG17+ lifted the old restriction on NOT VALID for/
-- referencing partitioned tables, and we're on PG18, so this applies uniformly here.
-- Left un-validated on purpose for now (undeployed / local-speed tradeoff) -- add a
-- VALIDATE CONSTRAINT pass (see partitioning/02_validate_native_partitioning_fks.sql for
-- the pattern) before this migration is treated as prod-ready.
ALTER TABLE hfj_idx_cmb_tok_nu      ADD CONSTRAINT fk_idxcmbtoknu_res_id        FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_idx_cmp_string_uniq ADD CONSTRAINT fk_idxcmpstruniq_res_id      FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_link            ADD CONSTRAINT fk_reslink_source            FOREIGN KEY (src_resource_id, partition_id) REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_link            ADD CONSTRAINT fk_reslink_target            FOREIGN KEY (target_resource_id, target_res_partition_id) REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_param_present   ADD CONSTRAINT fk_resparmpres_resid         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_tag             ADD CONSTRAINT fk_restag_resource           FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_ver             ADD CONSTRAINT fk_resource_history_resource FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_res_ver_prov        ADD CONSTRAINT fk_resverprov_res_pid        FOREIGN KEY (res_pid, partition_id)         REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_history_tag         ADD CONSTRAINT fk_historytag_history        FOREIGN KEY (partition_id, res_ver_pid)     REFERENCES hfj_res_ver(partition_id, pid) NOT VALID;
ALTER TABLE trm_codesystem          ADD CONSTRAINT fk_trmcodesystem_res         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE trm_codesystem_ver      ADD CONSTRAINT fk_codesysver_res_id         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE trm_concept_map         ADD CONSTRAINT fk_trmconceptmap_res         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE trm_valueset            ADD CONSTRAINT fk_trmvalueset_res           FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE mpi_link                ADD CONSTRAINT fk_empi_link_golden_resource FOREIGN KEY (golden_resource_pid, golden_resource_partition_id) REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE mpi_link                ADD CONSTRAINT fk_empi_link_person          FOREIGN KEY (person_pid, person_partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE mpi_link                ADD CONSTRAINT fk_empi_link_target          FOREIGN KEY (target_pid, target_partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE npm_package_ver         ADD CONSTRAINT fk_npm_pkv_resid             FOREIGN KEY (binary_res_id, partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE npm_package_ver_res     ADD CONSTRAINT fk_npm_pkvr_resid            FOREIGN KEY (binary_res_id, partition_id)   REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_coords        ADD CONSTRAINT fkc97mpk37okwu8qvtceg2nh9vn  FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_date          ADD CONSTRAINT fk_sp_date_res               FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_number        ADD CONSTRAINT fk_sp_number_res             FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_quantity      ADD CONSTRAINT fk_sp_quantity_res           FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_quantity_nrml ADD CONSTRAINT fk_sp_quantitynm_res         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_string        ADD CONSTRAINT fk_spidxstr_resource         FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_token         ADD CONSTRAINT fk_sp_token_res              FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;
ALTER TABLE hfj_spidx_uri           ADD CONSTRAINT fkgxsreutymmfjuwdswv3y887do  FOREIGN KEY (res_id, partition_id)          REFERENCES hfj_resource(res_id, partition_id) NOT VALID;

-- G. Register named partitions (default partition 0 is implicit in HAPI) -----------
-- Partition name = the district code string (UHIS-1882 decision 1: URL-path tenant = code).
INSERT INTO hfj_partition (part_id, part_name, part_desc)
VALUES (52, '52', 'District LALMONIRHAT (BBS code 52)')
ON CONFLICT (part_id) DO NOTHING;
