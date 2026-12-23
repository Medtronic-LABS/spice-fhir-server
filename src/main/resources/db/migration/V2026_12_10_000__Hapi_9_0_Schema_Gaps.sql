-- ============================================================================
-- Close HAPI FHIR 9.0 entity gaps (UHIS-3903 / UHIS-3904)
-- ----------------------------------------------------------------------------
-- HAPI 9.0.0 changed its JPA schema even though the changelog calls the schema
-- unchanged: with hbm2ddl=validate (the prod default) startup fails with
-- "missing table [bt2_job_attachment]". HAPI normally ships these changes in its
-- own migrator, which this deployment does not run (Flyway owns DDL), so this
-- script mirrors what hbm2ddl=update adds to a database built on HAPI 8.10
-- (see V2026_09_22_001__Hapi_8_10_Schema_Gaps.sql for the same pattern).
--
-- Derived by diffing pg_dump -s before/after booting HAPI 9.0.0 with
-- hbm2ddl=update on a restored production-like fhir_db. Idempotent: safe on a
-- database that already received some of these from an hbm2ddl=update run.
-- ============================================================================

-- Batch2 job attachments (new in HAPI 9.0)
CREATE TABLE IF NOT EXISTS bt2_job_attachment (
    attachment_id         character varying(100) NOT NULL,
    job_instance_id       character varying(100) NOT NULL,
    attachment_data       bytea NOT NULL,
    attachment_length_cmp bigint NOT NULL,
    attachment_length_uc  bigint NOT NULL,
    cmp_status            character varying(50) NOT NULL,
    content_type          character varying(50) NOT NULL,
    extra_chunk_idx       integer,
    filename              character varying(300) NOT NULL,
    CONSTRAINT bt2_job_attachment_pkey PRIMARY KEY (attachment_id, job_instance_id),
    CONSTRAINT fk_bt2ja_instance FOREIGN KEY (job_instance_id) REFERENCES bt2_job_instance (id)
);
CREATE INDEX IF NOT EXISTS idx_bt2ja_inst_id ON bt2_job_attachment (job_instance_id);

CREATE TABLE IF NOT EXISTS bt2_job_attachment_chunk (
    attachment_id   character varying(100) NOT NULL,
    chunk_index     integer NOT NULL,
    job_instance_id character varying(100) NOT NULL,
    attachment_data bytea NOT NULL,
    CONSTRAINT bt2_job_attachment_chunk_pkey PRIMARY KEY (attachment_id, chunk_index, job_instance_id),
    CONSTRAINT fk_bt2_job_attchnk_parent FOREIGN KEY (attachment_id, job_instance_id)
        REFERENCES bt2_job_attachment (attachment_id, job_instance_id)
);

-- Search cache uuid widened (48 -> 136)
ALTER TABLE hfj_search ALTER COLUMN search_uuid TYPE character varying(136);

-- Terminology: intended version ids and value set expansion error
ALTER TABLE trm_codesystem_ver ADD COLUMN IF NOT EXISTS cs_intended_version_id character varying(200);
ALTER TABLE trm_valueset ADD COLUMN IF NOT EXISTS expansion_error text;
ALTER TABLE trm_valueset ADD COLUMN IF NOT EXISTS vs_intended_version_id character varying(200);

-- New / changed indexes
CREATE INDEX IF NOT EXISTS idx_bt2ji_stat_ct_id ON bt2_job_instance (stat, create_time, id);
CREATE INDEX IF NOT EXISTS idx_idxcmbtoknu_hd ON hfj_idx_cmb_tok_nu (hash_complete, date_ordinal, res_id, partition_id);
CREATE INDEX IF NOT EXISTS idx_res_mod_created ON hfj_resource_modified (created_time);
