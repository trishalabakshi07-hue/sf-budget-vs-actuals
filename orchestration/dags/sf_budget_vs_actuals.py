"""
Daily refresh of the SF Budget vs. Actuals data product.

    extract (DataSF -> S3)  ->  load (S3 -> *_load tables)  ->  check each load
        ->  publish: swap BOTH tables into RAW, only after both checks pass
        ->  dbt source freshness  ->  dbt build (11 models + 35 tests)

Design notes
* Each run lands files in a dated S3 folder (citydata/<run date>/), so every
  load is auditable and can be replayed, and Snowflake's COPY never skips a
  file it has already seen.
* The source has no reliable change flag, so each run reloads the full window
  of fiscal years that can still change. Data is loaded into *_load tables,
  checked, then swapped into RAW. Each swap is atomic, and both happen in one
  task after both checks pass, so a bad file never replaces good data and the
  two tables are always from the same run.
* dbt runs only after publishing. A failing dbt test skips the models downstream
  of it, but models already rebuilt in that run stay rebuilt. Production would
  use write-audit-publish: build into a separate schema, run every test, then
  swap the schema in only if all pass (see orchestration/README.md).
* Any task failure retries twice, then calls notify_failure, which today only
  logs the error; wiring it to Slack or email is a one-line change there.
"""
from __future__ import annotations

import logging
from datetime import timedelta

import pendulum
import requests
from airflow.providers.amazon.aws.hooks.s3 import S3Hook
from airflow.providers.common.sql.operators.sql import SQLCheckOperator, SQLExecuteQueryOperator
from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import Variable, dag, task, task_group

log = logging.getLogger(__name__)

# ---------- settings (override with Airflow Variables, no code change) ----------
S3_BUCKET = Variable.get("sf_bva_s3_bucket", default="trishcitydatas3")
S3_PREFIX = Variable.get("sf_bva_s3_prefix", default="citydata")
YEARS_TO_LOAD = int(Variable.get("sf_bva_years_to_load", default="5"))
DBT_DIR = "/usr/local/airflow/include/dbt/sf_bva"   # copied in by orchestration/sync_dbt.sh
DBT_BIN = "/usr/local/airflow/dbt_venv/bin/dbt"
SNOWFLAKE_CONN = "snowflake_default"
STAGE = "finance.raw.datasf_s3_stage"

DATASETS = {
    # raw table name        : DataSF dataset id
    "budget": "xdgd-c79v",
    "spending_and_revenue": "bpnb-jwfb",
}
MIN_ROWS = {"budget": 100_000, "spending_and_revenue": 100_000}


def notify_failure(context):
    """Single place to wire alerts (Slack, email, PagerDuty)."""
    ti = context["task_instance"]
    log.error("SF BvA pipeline FAILED: dag=%s task=%s run=%s log=%s",
              ti.dag_id, ti.task_id, context.get("run_id"), ti.log_url)
    # e.g. SlackWebhookHook(slack_webhook_conn_id="slack_alerts").send(text=...)


def fiscal_year_of(date: pendulum.DateTime) -> int:
    """SF fiscal year runs Jul 1 - Jun 30, named for the year it ends."""
    return date.year + (1 if date.month >= 7 else 0)


@dag(
    dag_id="sf_budget_vs_actuals",
    schedule="0 6 * * *",                     # daily, after the overnight source refresh
    start_date=pendulum.datetime(2026, 12, 1, tz="America/Los_Angeles"),
    catchup=False,
    max_active_runs=1,
    default_args={
        "owner": "reports-analytics",
        "retries": 2,
        "retry_delay": timedelta(minutes=10),
        "on_failure_callback": notify_failure,
    },
    tags=["finance", "dbt", "snowflake"],
    doc_md=__doc__,
)
def sf_budget_vs_actuals():

    @task
    def extract(table: str, dataset_id: str, ds=None, logical_date=None) -> str:
        """Download the open window of fiscal years from DataSF and land it in S3."""
        first_fy = fiscal_year_of(logical_date) - YEARS_TO_LOAD + 1
        url = f"https://data.sfgov.org/resource/{dataset_id}.csv"
        params = {"$limit": 5_000_000, "$where": f"fiscal_year >= '{first_fy}'"}
        key = f"{S3_PREFIX}/{ds}/{table}.csv"
        local = f"/tmp/{table}_{ds}.csv"

        with requests.get(url, params=params, stream=True, timeout=600) as resp:
            resp.raise_for_status()
            with open(local, "wb") as fh:
                for chunk in resp.iter_content(chunk_size=1 << 20):
                    fh.write(chunk)

        S3Hook(aws_conn_id="aws_default").load_file(local, key=key, bucket_name=S3_BUCKET, replace=True)
        log.info("Landed s3://%s/%s (fiscal years >= %s)", S3_BUCKET, key, first_fy)
        return key

    refreshes = []
    for table, dataset_id in DATASETS.items():

        @task_group(group_id=f"refresh_{table}")
        def refresh(table=table, dataset_id=dataset_id):
            landed = extract.override(task_id="extract_to_s3")(table, dataset_id)

            load = SQLExecuteQueryOperator(
                task_id="copy_into_load_table",
                conn_id=SNOWFLAKE_CONN,
                split_statements=True,
                sql=f"""
                    create or replace table finance.raw.{table}_load like finance.raw.{table};
                    copy into finance.raw.{table}_load
                        from @{STAGE}/{{{{ ds }}}}/{table}.csv
                        match_by_column_name = case_insensitive
                        on_error = abort_statement;
                """,
            )

            check = SQLCheckOperator(
                task_id="check_load",
                conn_id=SNOWFLAKE_CONN,
                # every expression must be true, or the task fails and RAW is untouched
                sql=f"""
                    select
                        count(*) >= {MIN_ROWS[table]},
                        count_if(fiscal_year is null or revenue_or_spending is null) = 0,
                        max(try_to_timestamp(data_as_of)) >= dateadd(day, -14, current_date())
                    from finance.raw.{table}_load
                """,
            )

            landed >> load >> check

        refreshes.append(refresh())

    # Publish both tables together, and only after BOTH have loaded and passed their checks,
    # so RAW never holds a new budget next to old actuals (or the reverse).
    publish = SQLExecuteQueryOperator(
        task_id="publish_raw",
        conn_id=SNOWFLAKE_CONN,
        split_statements=True,
        sql="""
            alter table finance.raw.budget               swap with finance.raw.budget_load;
            alter table finance.raw.spending_and_revenue swap with finance.raw.spending_and_revenue_load;
            drop table if exists finance.raw.budget_load;
            drop table if exists finance.raw.spending_and_revenue_load;
        """,
    )

    dbt_env = {"DBT_PROFILES_DIR": DBT_DIR, "DBT_SEND_ANONYMOUS_USAGE_STATS": "False"}

    freshness = BashOperator(
        task_id="dbt_source_freshness",
        bash_command=f"cd {DBT_DIR} && {DBT_BIN} source freshness --target snowflake",
        env=dbt_env,
        append_env=True,
    )

    build = BashOperator(
        task_id="dbt_build",
        bash_command=(
            f"cd {DBT_DIR} && {DBT_BIN} build --target snowflake "
            "--vars '{apply_policies: true}'"
        ),
        env=dbt_env,
        append_env=True,
    )

    # both datasets must be loaded and checked before anything is published or rebuilt
    refreshes >> publish >> freshness >> build


sf_budget_vs_actuals()
