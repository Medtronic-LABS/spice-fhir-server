-- V2026_06_20_001__Insert_Search_Parameter_For_Appointment_Related_Person.sql
-- Registers the custom `related-person` reference search parameter on Appointment.
-- fhir-mapper (PatientTreatmentPlanServiceImpl) queries
-- `Appointment?related-person=<id>` when scheduling the next medical review;
-- without this parameter HAPI rejects the query with HAPI-0524
-- ("Unknown search parameter"), which breaks the NCD appointment / next medical
-- review date flow.
-- Idempotent: skipped if a SearchParameter with this fhir_id already exists
-- (e.g. it was registered at runtime via the FHIR REST API on this volume).
CREATE SEQUENCE IF NOT EXISTS SEQ_HFJ_RESOURCE START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;
SELECT SETVAL('SEQ_HFJ_RESOURCE', (SELECT MAX(RES_ID) FROM HFJ_RESOURCE));

CREATE SEQUENCE IF NOT EXISTS SEQ_HFJ_RES_VER START WITH 1 INCREMENT BY 1 NO MINVALUE NO MAXVALUE CACHE 1;
SELECT SETVAL('SEQ_HFJ_RES_VER', (SELECT MAX(PID) FROM HFJ_RES_VER));

DO $$
DECLARE
    new_res_id bigint;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.hfj_resource
        WHERE res_type = 'SearchParameter'
          AND res_deleted_at IS NULL
          AND fhir_id = 'appointment-related-person'
    ) THEN
        new_res_id := nextval('SEQ_HFJ_RESOURCE');

        INSERT INTO public.hfj_resource
        (res_id, partition_date, partition_id, res_deleted_at, res_version, has_tags, res_published, res_updated, fhir_id, sp_has_links, hash_sha256, sp_index_status, res_language, sp_cmpstr_uniq_present, sp_cmptoks_present, sp_coords_present, sp_date_present, sp_number_present, sp_quantity_nrml_present, sp_quantity_present, sp_string_present, sp_token_present, sp_uri_present, res_type, search_url_present, res_ver)
        VALUES(new_res_id, NULL, NULL, NULL, 'R4', false, now(), now(), 'appointment-related-person', false, NULL, 1, NULL, false, false, false, false, false, false, false, true, true, true, 'SearchParameter', false, 1);

        INSERT INTO public.hfj_res_ver
        (pid, partition_date, partition_id, res_deleted_at, res_version, has_tags, res_published, res_updated, res_encoding, request_id, res_text, res_id, res_text_vc, res_type, res_ver, source_uri)
        VALUES(nextval('SEQ_HFJ_RES_VER'), NULL, NULL, NULL, 'R4', false, now(), now(), 'JSON', NULL, NULL, new_res_id, '{
            "resourceType": "SearchParameter",
            "id": "appointment-related-person",
            "url": "http://mdtlabs.com/fhir/SearchParameter/Appointment-related-person",
            "name": "Search Appointment by related person",
            "status": "active",
            "publisher": "Medtronic LABS",
            "purpose": "Need to search for Appointment by participant actor reference",
            "description": "Search Appointment resources by participant actor reference",
            "code": "related-person",
            "base": [ "Appointment" ],
            "type": "reference",
            "expression": "Appointment.participant.actor",
            "target": [ "RelatedPerson", "Patient" ]
        }', 'SearchParameter', 1, NULL);
    END IF;
END $$;

SELECT setval('seq_resource_id', (SELECT MAX(RES_ID) FROM HFJ_RESOURCE));
SELECT setval('SEQ_RESOURCE_HISTORY_ID', (SELECT MAX(PID) FROM HFJ_RES_VER));
