-- ============================================================================
-- Close HAPI 8.10 entity gaps on a clean database built from V1
-- ----------------------------------------------------------------------------
-- V1__Create_Tables.sql is an old dump. Hibernate hbm2ddl=validate then fails
-- one missing column at a time (params_json_vc, storage_content_bin,
-- res_type_id, hash_complete, partition_date, ...). This one script adds the columns and tables HAPI 8.10
-- expects that V1 and V2026_08_02_000 do not create.
--
-- ADD COLUMN IF NOT EXISTS / CREATE TABLE IF NOT EXISTS is safe on a database
-- that already received some of these from an older hbm2ddl=update run.
-- ============================================================================

-- Batch2 / search / bulk-import columns
ALTER TABLE bt2_job_instance ADD COLUMN IF NOT EXISTS params_json_vc text;
ALTER TABLE bt2_job_instance ADD COLUMN IF NOT EXISTS report_vc text;
ALTER TABLE bt2_job_instance ADD COLUMN IF NOT EXISTS user_name character varying(200);
ALTER TABLE bt2_job_instance ADD COLUMN IF NOT EXISTS client_id character varying(200);
ALTER TABLE bt2_job_instance ADD COLUMN IF NOT EXISTS user_data_json text;

ALTER TABLE bt2_work_chunk ADD COLUMN IF NOT EXISTS chunk_data_vc text;
ALTER TABLE bt2_work_chunk ADD COLUMN IF NOT EXISTS next_poll_time timestamp without time zone;
ALTER TABLE bt2_work_chunk ADD COLUMN IF NOT EXISTS poll_attempts integer;

ALTER TABLE hfj_blk_import_jobfile ADD COLUMN IF NOT EXISTS job_contents_vc text;

ALTER TABLE hfj_search ADD COLUMN IF NOT EXISTS search_query_string_vc text;
ALTER TABLE hfj_search ADD COLUMN IF NOT EXISTS search_param_map_bin bytea;
ALTER TABLE hfj_search ADD COLUMN IF NOT EXISTS partition_id integer;

-- Unique combo-string index hashes added in HAPI 7.4 (nullable bigint)
ALTER TABLE hfj_idx_cmp_string_uniq ADD COLUMN IF NOT EXISTS hash_complete bigint;
ALTER TABLE hfj_idx_cmp_string_uniq ADD COLUMN IF NOT EXISTS hash_complete_2 bigint;

-- V2026_08_02 added partition_id here, but not partition_date
ALTER TABLE hfj_res_search_url ADD COLUMN IF NOT EXISTS partition_date date;

-- Binary storage: new bytea column; old large-object column is optional
ALTER TABLE hfj_binary_storage_blob ADD COLUMN IF NOT EXISTS storage_content_bin bytea;
ALTER TABLE hfj_binary_storage_blob ALTER COLUMN blob_data DROP NOT NULL;

-- Resource type lookup and search-param identity
CREATE SEQUENCE IF NOT EXISTS seq_resource_type START WITH 1 INCREMENT BY 1;
CREATE TABLE IF NOT EXISTS hfj_resource_type (
    res_type_id smallint NOT NULL,
    res_type    character varying(100) NOT NULL,
    CONSTRAINT hfj_resource_type_pkey PRIMARY KEY (res_type_id),
    CONSTRAINT idx_res_type_name UNIQUE (res_type)
);

CREATE SEQUENCE IF NOT EXISTS seq_spidx_identity START WITH 1 INCREMENT BY 1;
CREATE TABLE IF NOT EXISTS hfj_spidx_identity (
    sp_identity_id integer NOT NULL,
    hash_identity  bigint NOT NULL,
    res_type       character varying(100) NOT NULL,
    sp_name        character varying(256) NOT NULL,
    CONSTRAINT hfj_spidx_identity_pkey PRIMARY KEY (sp_identity_id),
    CONSTRAINT idx_hash_identity UNIQUE (hash_identity)
);

CREATE TABLE IF NOT EXISTS hfj_res_system (
    pid        bigint NOT NULL,
    system_url character varying(500) NOT NULL,
    CONSTRAINT hfj_res_system_pkey PRIMARY KEY (pid),
    CONSTRAINT idx_resident_sys UNIQUE (system_url)
);

CREATE TABLE IF NOT EXISTS hfj_res_identifier_pt_uniq (
    ident_system_pid bigint NOT NULL,
    ident_value      character varying(500) NOT NULL,
    fhir_id          character varying(64) NOT NULL,
    CONSTRAINT hfj_res_identifier_pt_uniq_pkey PRIMARY KEY (ident_system_pid, ident_value)
);

ALTER TABLE hfj_history_tag ADD COLUMN IF NOT EXISTS res_type_id smallint;
ALTER TABLE hfj_res_tag     ADD COLUMN IF NOT EXISTS res_type_id smallint;
ALTER TABLE hfj_resource    ADD COLUMN IF NOT EXISTS res_type_id smallint;
ALTER TABLE hfj_res_ver     ADD COLUMN IF NOT EXISTS res_type_id smallint;
ALTER TABLE hfj_res_link    ADD COLUMN IF NOT EXISTS src_res_type_id smallint;
ALTER TABLE hfj_res_link    ADD COLUMN IF NOT EXISTS target_res_type_id smallint;
ALTER TABLE hfj_res_link    ADD COLUMN IF NOT EXISTS target_res_partition_date date;

ALTER TABLE hfj_search_result ADD COLUMN IF NOT EXISTS resource_partition_id integer;

ALTER TABLE mpi_link_aud ADD COLUMN IF NOT EXISTS golden_resource_partition_id integer;
ALTER TABLE mpi_link_aud ADD COLUMN IF NOT EXISTS person_partition_id integer;
ALTER TABLE mpi_link_aud ADD COLUMN IF NOT EXISTS target_partition_id integer;

ALTER TABLE npm_package_ver ADD COLUMN IF NOT EXISTS pkg_author character varying(512);
ALTER TABLE npm_package_ver ADD COLUMN IF NOT EXISTS author_upper character varying(512);

ALTER TABLE trm_codesystem     ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_codesystem     ADD COLUMN IF NOT EXISTS current_version_partition_id integer;
ALTER TABLE trm_codesystem_ver ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_concept_map    ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_valueset       ADD COLUMN IF NOT EXISTS partition_date date;

ALTER TABLE trm_concept         ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_concept         ADD COLUMN IF NOT EXISTS parent_pids_vc text;
ALTER TABLE trm_concept_pc_link ADD COLUMN IF NOT EXISTS partition_id integer;

ALTER TABLE trm_concept_desig ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_concept_desig ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_concept_desig ADD COLUMN IF NOT EXISTS val_vc text;

ALTER TABLE trm_concept_property ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_concept_property ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_concept_property ADD COLUMN IF NOT EXISTS prop_val_bin bytea;

ALTER TABLE trm_concept_map_group       ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_concept_map_group       ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_concept_map_grp_element ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_concept_map_grp_element ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_concept_map_grp_elm_tgt ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_concept_map_grp_elm_tgt ADD COLUMN IF NOT EXISTS partition_date date;

ALTER TABLE trm_valueset_concept ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_valueset_concept ADD COLUMN IF NOT EXISTS partition_date date;
ALTER TABLE trm_valueset_concept ADD COLUMN IF NOT EXISTS source_direct_parent_pids_vc text;

ALTER TABLE trm_valueset_c_designation ADD COLUMN IF NOT EXISTS partition_id integer;
ALTER TABLE trm_valueset_c_designation ADD COLUMN IF NOT EXISTS partition_date date;
 