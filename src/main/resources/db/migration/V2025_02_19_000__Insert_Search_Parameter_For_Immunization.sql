-- V2025_02_19_000__Insert_Search_Parameter_For_Immunization.sql
CREATE SEQUENCE IF NOT EXISTS SEQ_HFJ_RESOURCE START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;
SELECT SETVAL('SEQ_HFJ_RESOURCE', (SELECT MAX(RES_ID) FROM HFJ_RESOURCE));

CREATE SEQUENCE IF NOT EXISTS SEQ_HFJ_RES_VER START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;
SELECT SETVAL('SEQ_HFJ_RES_VER', (SELECT MAX(PID) FROM HFJ_RES_VER));

INSERT INTO public.hfj_resource
(res_id, partition_date, partition_id, res_deleted_at, res_version, has_tags, res_published, res_updated, fhir_id, sp_has_links, hash_sha256, sp_index_status, res_language, sp_cmpstr_uniq_present, sp_cmptoks_present, sp_coords_present, sp_date_present, sp_number_present, sp_quantity_nrml_present, sp_quantity_present, sp_string_present, sp_token_present, sp_uri_present, res_type, search_url_present, res_ver)
VALUES(nextval('SEQ_HFJ_RESOURCE'), NULL, NULL, NULL, 'R4', false, now(), now(), currval('SEQ_HFJ_RESOURCE'), false, NULL, 1, NULL, false, false, false, false, false, false, false, true, true, true, 'SearchParameter', false, 1);

INSERT INTO public.hfj_res_ver
(pid, partition_date, partition_id, res_deleted_at, res_version, has_tags, res_published, res_updated, res_encoding, request_id, res_text, res_id, res_text_vc, res_type, res_ver, source_uri)
VALUES(nextval('SEQ_HFJ_RES_VER'), NULL, NULL, NULL, 'R4', false, now(), now(), 'JSON', NULL, NULL, currval('SEQ_HFJ_RESOURCE'), '{
                                                                                                                                      "resourceType": "SearchParameter",
                                                                                                                                      "id": "immunization-encounter",
                                                                                                                                      "url": "http://example.org/fhir/SearchParameter/immunization-encounter",
                                                                                                                                      "name": "ImmunizationEncounter",
                                                                                                                                      "status": "active",
                                                                                                                                      "description": "Search Immunization resources by encounter reference",
                                                                                                                                      "code": "encounter",
                                                                                                                                      "base": [
                                                                                                                                          "Immunization"
                                                                                                                                      ],
                                                                                                                                      "type": "reference",
                                                                                                                                      "expression": "Immunization.encounter",
                                                                                                                                      "target": [
                                                                                                                                          "Encounter"
                                                                                                                                      ]
                                                                                                                                  }', 'SearchParameter', 1, NULL);

SELECT setval('seq_resource_id', (SELECT MAX(RES_ID) FROM HFJ_RESOURCE));
SELECT setval('SEQ_RESOURCE_HISTORY_ID', (SELECT MAX(PID) FROM HFJ_RES_VER));
SELECT setval('SEQ_RESTAG_ID', (SELECT MAX(PID) FROM hfj_res_tag hrt ));
SELECT setval('SEQ_SPIDX_COORDS', (SELECT MAX(SP_ID) FROM hfj_spidx_coords hsc));
SELECT setval('SEQ_SPIDX_DATE', (SELECT MAX(SP_ID) FROM hfj_spidx_date hsd));
SELECT setval('SEQ_SPIDX_NUMBER', (SELECT MAX(SP_ID) FROM hfj_spidx_number hsn));
SELECT setval('SEQ_SPIDX_QUANTITY', (SELECT MAX(SP_ID) FROM hfj_spidx_quantity hsq ));
SELECT setval('SEQ_SPIDX_STRING', (SELECT MAX(SP_ID) FROM hfj_spidx_string hss ));
SELECT setval('SEQ_SPIDX_TOKEN', (SELECT MAX(SP_ID) FROM hfj_spidx_token hss ));
SELECT setval('SEQ_SPIDX_URI', (SELECT MAX(SP_ID) FROM hfj_spidx_uri hss ));
SELECT setval('SEQ_RESLINK_ID', (SELECT MAX(PID) FROM hfj_res_link hrl ));