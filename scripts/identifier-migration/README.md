# UHIS-3089 – Phase 1: FHIR identifiers → extensions

Moves 8 non-searched identifiers to extensions: Observation `type`; RelatedPerson `village-name`,
`updated-at`, `marital-status`, `disability`; ServiceRequest `closed-reason`; Group `updated-at`,
`disability-persons-count`.

## Steps

1. **Branches:** `feature/uhis-3089` in fhir-mapper, fhir-server and user-service.
2. **Build and deploy fhir-mapper.**
3. **Turn the flag on** in `user-service/.env` and restart fhirmapper:
   ```
   FHIR_ATTRIBUTES_PHASE1_ENABLED=true
   ```
4. **Back up the FHIR DB.** This backup is the rollback; there is no rollback script.
5. **Run the backfill:**
   ```bash
   docker exec -i user-service-postgres-1 psql -U postgres -d <fhir_db> \
       -v base=<HAPI_IDENTIFIER_URL> -f - < phase1/phase1_backfill.sql
   ```
   Takes about 7 minutes locally.
6. **Check the end of the output:**
   - the `before` and `after` lines (versions / max_pid / max_res_updated) are identical;
   - `remaining Phase-1 identifier tokens` shows 0 rows.
7. **Restart fhirserver,** then run `VACUUM ANALYZE hfj_spidx_token; VACUUM ANALYZE hfj_res_ver;`.

**If anything goes wrong:** restore the backup from last back.

**Order matters:** always turn the flag on (step 3) before the backfill (step 5).
