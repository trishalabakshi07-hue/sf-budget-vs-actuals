# Orchestration with Airflow

One DAG, `sf_budget_vs_actuals`, refreshes the data product every day at 6:00 a.m. Pacific.

```
refresh_budget:                extract_to_s3 → copy_into_load_table → check_load → swap_into_raw ─┐
refresh_spending_and_revenue:  extract_to_s3 → copy_into_load_table → check_load → swap_into_raw ─┴→ dbt_source_freshness → dbt_build
```

| Task | What it does | Why |
|---|---|---|
| `extract_to_s3` | Downloads the fiscal years that can still change (default: last 5) from the DataSF API to `s3://<bucket>/citydata/<run date>/` | Dated folders keep every load auditable and replayable |
| `copy_into_load_table` | `COPY INTO` a fresh `*_load` table from the external stage | Never touches the live RAW table |
| `check_load` | Fails unless: enough rows, no missing fiscal year or revenue/spending, `data_as_of` within 14 days | A bad or stale file never replaces good data |
| `swap_into_raw` | `ALTER TABLE ... SWAP WITH` | Atomic: dashboards never see a half-loaded table |
| `dbt_source_freshness` | `dbt source freshness` | Second line of defense on staleness |
| `dbt_build` | `dbt build` (models + 46 tests, row access policy re-attached) | Marts rebuild only if tests pass |

Failures retry twice (10 minutes apart), then call `notify_failure`, the single place to plug in Slack or email.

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
