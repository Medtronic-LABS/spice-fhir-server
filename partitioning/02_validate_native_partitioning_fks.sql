-- ============================================================================
-- UHIS-1882 / UHIS-1883 : Validate the NOT VALID FKs added by
-- 01_native_partitioning_initial.sql
-- ----------------------------------------------------------------------------
-- Run this AFTER the maintenance window has closed and the app is back online.
-- 01_native_partitioning_initial.sql adds these FKs as NOT VALID so the cutover
-- transaction doesn't pay the cost of scanning every hot table inline. Each
-- VALIDATE CONSTRAINT below does that scan instead -- but VALIDATE CONSTRAINT
-- only takes a SHARE UPDATE EXCLUSIVE lock, which does not block concurrent
-- reads or writes, so it's safe to run against a live serving DB.
--
-- Not wrapped in a single transaction on purpose: each VALIDATE commits its
-- own progress, and if this is interrupted partway through, already-validated
-- constraints stay valid (Postgres tracks convalidated per-constraint) -- just
-- re-run the script, it's idempotent (a validated constraint is a fast no-op).
--
--     psql "$FHIR_DATASOURCE_URL" -v ON_ERROR_STOP=1 \
--          -f partitioning/02_validate_native_partitioning_fks.sql
--
-- Verify nothing was left NOT VALID when this finishes:
--     SELECT conrelid::regclass, conname FROM pg_constraint
--     WHERE contype = 'f' AND NOT convalidated;
-- ============================================================================

ALTER TABLE hfj_idx_cmb_tok_nu      VALIDATE CONSTRAINT fk_idxcmbtoknu_res_id;
ALTER TABLE hfj_idx_cmp_string_uniq VALIDATE CONSTRAINT fk_idxcmpstruniq_res_id;
ALTER TABLE hfj_res_link            VALIDATE CONSTRAINT fk_reslink_source;
ALTER TABLE hfj_res_link            VALIDATE CONSTRAINT fk_reslink_target;
ALTER TABLE hfj_res_param_present   VALIDATE CONSTRAINT fk_resparmpres_resid;
ALTER TABLE hfj_res_tag             VALIDATE CONSTRAINT fk_restag_resource;
ALTER TABLE hfj_res_ver             VALIDATE CONSTRAINT fk_resource_history_resource;
ALTER TABLE hfj_res_ver_prov        VALIDATE CONSTRAINT fk_resverprov_res_pid;
ALTER TABLE hfj_history_tag         VALIDATE CONSTRAINT fk_historytag_history;
ALTER TABLE trm_codesystem          VALIDATE CONSTRAINT fk_trmcodesystem_res;
ALTER TABLE trm_codesystem_ver      VALIDATE CONSTRAINT fk_codesysver_res_id;
ALTER TABLE trm_concept_map         VALIDATE CONSTRAINT fk_trmconceptmap_res;
ALTER TABLE trm_valueset            VALIDATE CONSTRAINT fk_trmvalueset_res;
ALTER TABLE mpi_link                VALIDATE CONSTRAINT fk_empi_link_golden_resource;
ALTER TABLE mpi_link                VALIDATE CONSTRAINT fk_empi_link_person;
ALTER TABLE mpi_link                VALIDATE CONSTRAINT fk_empi_link_target;
ALTER TABLE npm_package_ver         VALIDATE CONSTRAINT fk_npm_pkv_resid;
ALTER TABLE npm_package_ver_res     VALIDATE CONSTRAINT fk_npm_pkvr_resid;
ALTER TABLE hfj_spidx_coords        VALIDATE CONSTRAINT fkc97mpk37okwu8qvtceg2nh9vn;
ALTER TABLE hfj_spidx_date          VALIDATE CONSTRAINT fk_sp_date_res;
ALTER TABLE hfj_spidx_number        VALIDATE CONSTRAINT fk_sp_number_res;
ALTER TABLE hfj_spidx_quantity      VALIDATE CONSTRAINT fk_sp_quantity_res;
ALTER TABLE hfj_spidx_quantity_nrml VALIDATE CONSTRAINT fk_sp_quantitynm_res;
ALTER TABLE hfj_spidx_string        VALIDATE CONSTRAINT fk_spidxstr_resource;
ALTER TABLE hfj_spidx_token         VALIDATE CONSTRAINT fk_sp_token_res;
ALTER TABLE hfj_spidx_uri           VALIDATE CONSTRAINT fkgxsreutymmfjuwdswv3y887do;
