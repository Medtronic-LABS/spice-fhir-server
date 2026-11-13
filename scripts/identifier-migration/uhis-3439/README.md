# UHIS-3439 – normalise identifier base (drop the trailing slash)

Staging wrote identifiers with `HAPI_IDENTIFIER_URL=http://spice-uhis.org/identifier/` from 2026-07-17,
while prod, report-etl and the older data use `http://spice-uhis.org/identifier` (no slash). About 378k
staging resources carry the slash form (`.../identifier/x` instead of `.../identifierx`), in identifier
systems and in extension URLs. This moves them back.

## Steps

1. **Revert the ConfigMap first** (`HAPI_IDENTIFIER_URL` without the slash, branch
   `fix/uhis-3439-revert-hapi-identifier-url` in deploy-scripts), sync, restart fhir-mapper. Otherwise new
   writes re-create slash-form data. Also check for a duplicate set of custom SearchParameters registered under
   the slash form.
2. **Back up `fhir_db`.** The backup is the rollback; there is no rollback script.
3. **Dry run** (default, changes nothing; shows the count per type and any LOB-stored bodies it would skip):
   ```bash
   psql -d <fhir_db> -v base=http://spice-uhis.org/identifier -f normalise_identifier_base.sql
   ```
   The to-do total should be about 377,782 on staging. The LOB check must return 0 rows.
4. **Real run:**
   ```bash
   psql -d <fhir_db> -v base=http://spice-uhis.org/identifier -v dry_run=0 -f normalise_identifier_base.sql
   ```
   Check that the `before` and `after` lines are identical and `remaining` is 0.
5. **Rebuild the token index** for the affected types. `$reindex` does not create versions or change
   `_lastUpdated`. Run one per type from the "rewritten per resource type" output:
   ```bash
   for t in Appointment Condition DeviceRequest DiagnosticReport Encounter Group MedicationDispense \
            MedicationRequest Observation Patient Procedure RelatedPerson ServiceRequest; do
     curl -sS -X POST "$FHIR/\$reindex" -H 'Content-Type: application/fhir+json' \
       -H "Authorization: Bearer $TOKEN" -H 'client: job' \
       -d "{\"resourceType\":\"Parameters\",\"parameter\":[{\"name\":\"url\",\"valueString\":\"$t?\"}]}"
   done
   ```
   `$FHIR` is the fhir-server base (e.g. `http://fhirserver:8080/fhir` from inside the cluster) and `$TOKEN`
   is a job-user token from auth-service (login with client `job`). The `AuthenticationInterceptor` requires
   both headers. Run one type at a time and wait for its batch2 job to finish before the next (the response
   returns a job id). Confirm the parameter names against the server's `$reindex` definition
   (`GET $FHIR/metadata`): this build is HAPI 8.10 and uses the batch2 `ReindexProvider`.
6. **Verify** with the original query: no `sp_system` starting with `<base>/` should remain.
   Then restart fhirserver, run `VACUUM ANALYZE hfj_spidx_token; VACUUM ANALYZE hfj_res_ver;`, re-run
   report-etl and check the HTN/DM KPIs.

## Limits
- Only the current version's JSON is rewritten; older versions in history keep the slash form.
- Bodies stored in the `res_text` LOB (not `res_text_vc`) are not handled; the dry run reports them.
