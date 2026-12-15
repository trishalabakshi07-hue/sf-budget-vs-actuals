# SF Budget vs. Actuals: dbt project

The data product behind a Budget vs. Actuals dashboard. For every department and fiscal year it shows the budget, the actual amount, the variance and the percent of budget used, with spending and revenue kept separate.

## Run it

```bash
pip install -r requirements.txt  # pinned dbt-core, dbt-snowflake, dbt-duckdb
# Put the two DataSF CSVs in data/raw/ as budget.csv and spending_and_revenue.csv.
# Download them from the API endpoint so the header row uses field names (fiscal_year, ...),
# not display names ("Fiscal Year", ...), and raise the default 1,000-row limit:
#   https://data.sfgov.org/resource/xdgd-c79v.csv?$limit=2000000&$where=fiscal_year>='2022'
#   https://data.sfgov.org/resource/bpnb-jwfb.csv?$limit=2000000&$where=fiscal_year>='2022'
# (or: python scripts/make_sample_data.py   for a synthetic sample with the same shape)
python scripts/load_raw.py
dbt build --profiles-dir .                       # local DuckDB
dbt build --profiles-dir . --target dev          # Snowflake, your own DEV_<user>_* schemas (set SNOWFLAKE_* env vars)
dbt build --profiles-dir . --target snowflake --vars '{apply_policies: true}'   # Snowflake production schemas
# First time on Snowflake: run snowflake/01_setup_and_load.sql before the first build, and snowflake/02_governance.sql after it.
```

## Layers

| Layer | Models | Purpose |
|---|---|---|
| raw | `raw.budget`, `raw.spending_and_revenue` | Untouched copies of the source, all text |
| staging | `stg_budget`, `stg_actuals` | Types, names, fiscal year, blank or inconsistent codes. Same rules for both datasets; no rows dropped |
| intermediate | `int_chartfield_lines`, `int_fiscal_years` | Both datasets stacked together; which fiscal years are in scope and which are complete |
| marts | `dim_organization`, `dim_account`, `dim_fund` | The three chartfield hierarchies, built by one macro and shared by budget and actuals |
| | `fct_budget_vs_actuals` | Grain: fiscal year × spending/revenue × program × sub-object × fund category |
| | `mart_department_budget_vs_actuals` | Department rollup (also the public grain) |
| | `mart_budget_vs_actuals_detail` | Wide detail table with every hierarchy level, for the dashboard |
| | `rpt_spending_variance_latest_complete_fy` | Answers: which departments are most over or under their spending budget? |

## Key decisions

- **Grain:** the lowest level that budget and actuals share. Actuals are aggregated to that level **before** being combined with budget, so nothing is double counted. Stacking both datasets (`union all`) and then summing to the grain has the effect of a full outer join: budget-only and actual-only lines both survive, with the missing side as 0.
- **Blank codes become `UNASSIGNED`, not NULL.** Every dollar stays visible and is included in the totals.
- **Renames:** facts join on codes. Each dimension shows a code's most recent name, so history rolls up under today's name.
- **Dimension keys** are built from the full code path (group|dept|program), because a leaf code may not be unique across parents.
- **Budget scope.** Not every dollar of actuals can be compared with the annual budget. Each fact row is labeled with a `budget_scope`: **Annual operating**, **Debt service**, **Transfers and reserves**, **Projects, grants and other** (multi-year authority, so one year's % used is meaningless), or **Outside annual budget** (pension, investment and private-purpose trusts, plus related agencies such as the Retirement System and the school districts). The over/under ranking uses Annual operating only. Nothing is dropped, and the tie-out still covers every dollar. The rules are code lists in `dbt_project.yml` that finance can review.
- **Budget = adopted budget (AAO).** Supplemental appropriations made mid-year are not in the Budget dataset, so a department with a supplemental will look over budget.
- **Variance = actual − budget** everywhere. `is_variance_favorable` handles the opposite meaning for spending and revenue.
- **The current FY** comes from the latest `data_as_of` in the source, not the system clock. `is_fiscal_year_complete` flags partial years.
- **Snowflake portability:** the SQL avoids adapter-specific functions. Reserved column names (`"CHARACTER"`, `"OBJECT"`) are quoted.

## Tests (35, all passing on the real DataSF extract, FY2023–FY2027 in scope)

`dbt build` reports PASS=46 because it counts the 11 models it builds as well as the 35 tests.

- **`assert_totals_tie_to_raw`**: budget and actual totals in the fact table and the department mart match the raw tables to the cent, per fiscal year and spending/revenue. Raw totals are computed independently of the staging logic. I checked that this test fails when one department-year of actuals is removed.
- `assert_no_rows_lost_in_staging`, `assert_variance_math`, `assert_one_name_per_code` (the dimension naming rule holds), plus unique, not-null, accepted-values and relationship tests on every key.
- Source freshness thresholds are set on raw.

## Docs

- `docs/for_finance_managers.md`: the pipeline explained for a non-technical finance manager
- `docs/short_answers.md`: Sections 2–4 (incremental loads, governance, migration) and the optional dev-to-production process
- `snowflake/01_setup_and_load.sql`: warehouse, database, raw tables, stage and COPY load
- `snowflake/03_airflow_loader.sql`: the LOADER role the Airflow pipeline uses
- `orchestration/`: Airflow DAG for the daily refresh (DataSF → S3 → Snowflake → checks → dbt build), see its README
- `snowflake/02_governance.sql`: roles, row access policy, secure public view, PII masking (run after dbt)
