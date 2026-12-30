# UHIS-2964 – Phase 2: FHIR identifiers → extensions

Moves 9 attributes. RelatedPerson: `created-at`, `modified-time`, `is-household-head`, `household-reference-id`.
Group: `created-at`, `modified-time`, `household-type`, `monthly-income`, `household-head-occupation`.

Script: `phase2_backfill.sql`. It is a **dry run unless you pass `-v dry_run=0`**.

> The code must be merged and deployed first.

**The script does nothing on a database that is not partitioned**: it only processes rows whose `partition_id`
is the `part` you pass.

If a system occurs more than once on a resource, one non-blank value is kept: the **first on a Group**, the
**last on a RelatedPerson** (fhir-mapper and the report ETL read it the same way). If every copy is blank, no
extension is written.

## Environments

| | Dev | Training | Production |
|---|---|---|---|
| FHIR database | `fhir_dev` | `fhir_prod_2` (training, despite the name) | get from DevOps |
| DB host | `10.237.0.5` | `10.237.0.5` | get from DevOps |
| Reached through | training bastion | training bastion | get from DevOps |
| k8s namespace | confirm with `kubectl get ns` | `spice-uhis-training` | `<prod-namespace>` |
| deploy-scripts config | `overlays/dev/config.env` | `overlays/training/config.env` | `overlays/prod/config.env` |

Dev and training are on the same DB server. Check the database name before every command.

`HAPI_IDENTIFIER_URL` in `deploy-scripts/base/config.common.env` is `http://spice-uhis.org/identifier`
(no trailing slash).

## Order (same in every environment: dev, then training, then production)

1. Release the report ETL that reads both shapes (all report-etl cronjobs). **The old ETL reports success but
   loses dates, household type, income status, occupation and the head flag.**
2. Release fhir-mapper with the flag off.
3. Turn the flag on.
4. Back up the FHIR database.
5. Dry run, then backfill, one district at a time.
6. Verify, restart fhirserver, vacuum.
7. Release N+1 removes the identifier fallback.

## 1. Turn the flag on

In `deploy-scripts`, on a ticket branch (skill `add-env-variable`), add to the environment's `config.env`:

```
FHIR_ATTRIBUTES_PHASE2_ENABLED=true
```

After the PR is merged and deployed:

```bash
NS=<namespace>
kubectl -n $NS rollout restart deploy/fhir-mapper-deployment
kubectl -n $NS rollout status  deploy/fhir-mapper-deployment
kubectl -n $NS exec deploy/fhir-mapper-deployment -- printenv FHIR_ATTRIBUTES_PHASE2_ENABLED   # true
```

## 2. Back up

Take a snapshot or dump of the FHIR database and write down its id. **It is the only rollback.**

## 3. Copy the script to the bastion

Dev and training:

```bash
KEY=<path to your training bastion key>
BASTION=bastion@8.231.108.18
cd fhir-server/scripts/identifier-migration/phase2
scp -i $KEY -o IdentitiesOnly=yes phase2_backfill.sql $BASTION:~/
ssh -i $KEY -o IdentitiesOnly=yes $BASTION
```

Production: the same with the production bastion and key.

## 4. Connect and check (on the bastion)

Use `tmux`, so a dropped SSH session does not stop the run. Connect to Postgres directly, **not pgbouncer**.
psql asks for the password; do not put it in a file or on the command line.

```bash
tmux new -s uhis2964
export PGHOST=10.237.0.5 PGPORT=5432
export PGDATABASE=fhir_dev          # training: fhir_prod_2
export PGUSER=<write user>          # training: fhir_user
BASE=http://spice-uhis.org/identifier

psql -W <<'SQL'
select current_database(), current_user, inet_server_port();
select has_table_privilege('hfj_res_ver','UPDATE')      as upd_res_ver,
       has_table_privilege('hfj_resource','UPDATE')     as upd_resource,
       has_table_privilege('hfj_spidx_token','DELETE')  as del_token,
       has_database_privilege(current_database(),'TEMP') as temp;
select part_id, part_name from hfj_partition order by 1;
select sp_system from hfj_spidx_token
 where sp_name = 'identifier' and res_type = 'Group' and sp_system like '%created-at' limit 1;
SQL
```

All four privileges must be `t`. The last query must show `<BASE>created-at`; if `BASE` is wrong the dry run
finds nothing.

## 5. Dry run (changes nothing)

```bash
psql -W -v base=$BASE -v part=52 -f phase2_backfill.sql 2>&1 | tee dry_52.log
```

`part` is the district code (52 = Lalmonirhat). Read the **CANNOT be converted** table before going on. Those
resources are left untouched.

Also read **identifiers repeated or blank**. `values_differ` counts the resources where one copy's value will be
discarded. Check some of them before a production backfill. No rows means none are affected.

## 6. Backfill (writes)

One district, off-peak. Start with a small one.

Each batch locks its `hfj_resource` rows until it commits, and HAPI writes to those rows wait. The default batch
is 5,000; **in production use a smaller one** by adding `-v batch=1000`.

```bash
psql -W -v base=$BASE -v part=52 -v dry_run=0 -f phase2_backfill.sql 2>&1 | tee run_52.log
```

Check `run_52.log`:

- `before` and `after` (versions / max_pid / max_res_updated) are identical. Live writes also move them.
- `remaining Phase-2 identifier tokens` shows 0 rows.
- `converted per resource type` shows `open = 0`.

The script commits after every batch. If it stops, run the same command again; it takes only what is left.
Then repeat steps 5 and 6 for each other district.

## 7. Finish

```bash
kubectl -n <namespace> rollout restart deploy/fhirserver-deployment
kubectl -n <namespace> rollout status  deploy/fhirserver-deployment
```

```bash
psql -W -c 'VACUUM ANALYZE hfj_spidx_token' -c 'VACUUM ANALYZE hfj_res_ver'
```

(`VACUUM` needs the table owner.) Then check in the app: open a household and a member, run the report ETL, and
confirm household type, income status, occupation, dates and head flag are still filled.

## If something goes wrong

Restore the backup from step 2. Turning the flag off does not undo the backfill; it is still safe, because a
value already in an extension keeps being written there.

## Notes

- System `<base>` + name → extension `<base>fhir/StructureDefinition/` + name. `is-household-head` is
  `valueBoolean`, `monthly-income` is `valueDecimal`, the rest `valueString`.
- No new versions are created and `pid` and `_lastUpdated` are not changed, so devices do not re-sync.
- These values are no longer searchable after conversion.
- Staging follows the same steps with `overlays/staging/config.env` and namespace `<staging-namespace>`.

## Local (for testing)

```bash
docker exec -i user-service-postgres-1 psql -U postgres -d <fhir_db> \
    -v base=http://spice-uhis.org/identifier -v part=52 -f - < phase2_backfill.sql
```
