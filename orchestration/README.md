# Orchestration with Airflow

One DAG, `sf_budget_vs_actuals`, refreshes the data product every day at 6:00 a.m. Pacific.

```
refresh_budget:                extract_to_s3 → copy_into_load_table → check_load ─┐
refresh_spending_and_revenue:  extract_to_s3 → copy_into_load_table → check_load ─┴→ publish_raw → dbt_source_freshness → dbt_build
```

| Task | What it does | Why |
|---|---|---|
| `extract_to_s3` | Downloads the fiscal years that can still change (default: last 5) from the DataSF API to `s3://<bucket>/citydata/<run date>/` | Dated folders keep every load auditable and replayable |
| `copy_into_load_table` | `COPY INTO` a fresh `*_load` table from the external stage | Never touches the live RAW table |
| `check_load` | Fails unless: enough rows, no missing fiscal year or revenue/spending, `data_as_of` within 14 days | A bad or stale file never replaces good data |
| `publish_raw` | `ALTER TABLE ... SWAP WITH` for **both** tables, after **both** checks pass | Each swap is atomic, and RAW always holds budget and actuals from the same run |
| `dbt_source_freshness` | `dbt source freshness` | Second line of defense on staleness |
| `dbt_build` | `dbt build` (11 models + 35 tests; row access policy and consumer grants re-applied) | A failing test skips everything downstream of it |

Failures retry twice (10 minutes apart), then call `notify_failure`. **Today it only writes the error to the Airflow log.** Connecting it to Slack or email is a one-line change in that function (for example `SlackWebhookHook(...).send(...)`), once the team's alert channel and credentials exist.

## Known limit, and the production fix: write-audit-publish

The RAW tables are protected: nothing is published unless both loads pass their checks. The **marts** are not protected the same way. `dbt build` rebuilds models in order, and if a test fails partway through, the models it had already rebuilt stay rebuilt, while everything downstream of the failure is skipped. For a short time, users could see a mix of new and old marts.

In production I'd close that gap with **write-audit-publish**:
1. **Write:** build everything into a separate schema (for example `MARTS_CANDIDATE`), never the live one.
2. **Audit:** run all 35 tests, the tie-out included, against that schema.
3. **Publish:** only if every test passes, swap it in with `ALTER SCHEMA MARTS_CANDIDATE SWAP WITH MARTS`, which is atomic. Grants and the row access policy are applied before the swap.

If anything fails, the live marts are untouched and yesterday's numbers stay up.

## Run it locally (Astro CLI + Docker Desktop)

```bash
brew install astro                       # once
cd orchestration
astro dev init                           # answer "y" to initialize in a non-empty folder; keeps our files
cp .env.example .env                     # then fill in .env (never commit it)
./sync_dbt.sh                            # copies the dbt project into include/ (rerun after model changes)
astro dev start                          # Airflow UI at http://localhost:8080
```

Before the first run:
1. Run `snowflake/03_airflow_loader.sql` in Snowsight (creates the `LOADER` role).
2. Give the AWS credentials in `.env` permission to **write** to the bucket (`s3:PutObject` on `arn:aws:s3:::<bucket>/citydata/*`). The Snowflake storage integration only reads.
3. In the Airflow UI, unpause the DAG and trigger a run.

Settings you can change without touching code (Admin → Variables): `sf_bva_s3_bucket`, `sf_bva_s3_prefix`, `sf_bva_years_to_load`.

## In production

- Run on a managed Airflow (Astronomer, Amazon MWAA or Google Cloud Composer) with credentials in a secrets backend, not `.env`.
- Use a Snowflake **service user with key-pair auth** for both connections.
- For finer-grained visibility, Astronomer Cosmos can render each dbt model as its own Airflow task.
- At larger volumes, replace the full-window reload with `MERGE` on a row hash (see `docs/short_answers.md`, Section 2).
