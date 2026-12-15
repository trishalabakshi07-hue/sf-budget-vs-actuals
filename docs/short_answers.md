# Sections 2–4: short answers

## 2. Keeping it current

The source has no reliable change flag, so `data_as_of` alone can't be trusted to find changes: it misses deletes, and it misses in-place edits that don't touch the timestamp. The answer below is split into what this project **runs today** and what I'd **add at larger scale**.

**Loading only what changed: what runs today (implemented in `orchestration/`)**
- A daily Airflow DAG (`orchestration/dags/sf_budget_vs_actuals.py`) pulls the **in-scope window** of fiscal years (the 5 years the models use) from DataSF into a dated S3 folder, so every load is kept and can be replayed.
- It `COPY`s the files into separate `*_load` tables, **checks** them (minimum row count, no missing fiscal year or revenue/spending, `data_as_of` within 14 days), and only after **both** pass **swaps** both into `RAW` with `ALTER TABLE ... SWAP WITH`. Each swap is atomic, and RAW always holds budget and actuals from the same run.
- Because the whole window is replaced, **deletes and in-place edits are always picked up**: a deleted row is simply absent from the new copy, and an edited row arrives with its new values, whatever its timestamp says.
- **Renamed codes** need no special handling. Facts join on *codes*, never names, and each dimension shows a code's most recent name (`hierarchy_dimension` macro). The `assert_one_name_per_code` test fails if a code ever carries two names in the same year.
- **Why full-window replacement:** about 330k rows reload in seconds on an XS warehouse, so it's the simplest design that is fully correct at this volume.

**At larger scale, or once auditors need a change history (designed, not built)**
- Pull only the **open window** (the current fiscal year plus the 1–2 prior years that can still be adjusted). Closed years are loaded once and frozen.
- `MERGE` each day's snapshot into a history table keyed on a **row hash** of all chartfields plus the amount: a hash in both old and new is unchanged; a new hash is inserted; a hash missing from the new snapshot is **soft-deleted** (`is_deleted`, `deleted_at`), so every change can be audited. In dbt this is a **snapshot** (`strategy='check'`, `invalidate_hard_deletes`) or an incremental model with `incremental_strategy='merge'`.
- If a code is **re-mapped** (for example, program A moves to department B), a small seeded **crosswalk table** applies the mapping in staging.

**Keeping Snowflake costs low**
- *Implemented:* an XS warehouse with `auto_suspend = 60` and a **resource monitor** that alerts at 80% of the credit quota and suspends at 100% (`snowflake/01_setup_and_load.sql`); staging and intermediate models are **views**, only the marts are tables; the pipeline runs once a day, after the source refresh, not on a fixed interval. A full `dbt build` takes about 12 seconds.
- *At scale:* separate warehouses for loading, transforming and BI, and incremental marts that recompute only the open fiscal years.

**Knowing quickly when something is wrong**
- *Implemented:*
  - **Load checks before the swap**: a bad or stale file fails the DAG and never replaces the data users see. This is the main safeguard.
  - **dbt source freshness**: warns if raw data is more than 2 days old, errors after 4.
  - **35 dbt tests** on every run, including the tie-out to raw. A failing test fails the run and skips every model downstream of it.
  - **Retries, then an alert hook**: each task retries twice, then calls `notify_failure`. Today it only logs the error; connecting it to Slack or email is a one-line change.
- *To add:* anomaly checks (a department's total moving more than X% day over day in a *closed* year, or a jump in the Unassigned bucket), and a "data as of" date on the dashboard. **Write-audit-publish** for the marts: a failing dbt test today skips the downstream models, but models already rebuilt in that run stay rebuilt. Building into a candidate schema, testing it, and swapping it in only if every test passes means the live marts never show a partly failed build (details in `orchestration/README.md`).

## 3. Access and governance

| Consumer | What they get | Mechanism |
|---|---|---|
| Public | Department totals only | **Secure view** over `mart_department_budget_vs_actuals`, granted to `PUBLIC_READER`. Detail tables are never granted. |
| Department finance staff | Full detail for their own department only | `DEPT_FINANCE` role + **row access policy** on `department_code`, driven by an entitlement table that maps groups to departments |
| Controller's Office analysts | Full detail for all departments | `CONTROLLER_ANALYST` role, which the policy lets through |

Roles are layered: each role inherits the one below it. They are **granted to identity-provider groups through SCIM**, never to individual users by hand. The policies are attached with dbt post-hooks, so rebuilding a model never removes them. The SQL is in `snowflake/02_governance.sql`.

**When HR and payroll data arrives:** it goes in a separate database or schema with its own roles, and finance roles get no access by default. Columns are **classified and tagged** (employee ID, name, compensation), with **tag-based masking policies** so any new tagged column is masked automatically. Payroll should reach finance only as aggregates, never at employee level.

**Keeping access correct over time:** access comes only from identity-provider group membership, so leavers lose it automatically. Quarterly access reviews use `ACCOUNT_USAGE.GRANTS_TO_USERS`, and `ACCESS_HISTORY` audits who queried tagged columns. Access rules are managed as code and reviewed in pull requests.

## 4. Migration

**Proving the new numbers match:**
1. Run the old and new reports **side by side** for several refresh cycles, on the same data cut-off date.
2. Automatically compare totals at every level: citywide, then by fiscal year and spending/revenue, then department, program, and account. The threshold is $0.00, or a documented rounding tolerance. Store the comparison results as a dbt model so they stay on record.
3. Have a few department finance managers sign off on their own department's numbers before the old report is retired.

**If one department is $2M off:**
1. **Narrow it down:** drill into the gap by fiscal year, then program, account and fund until it sits in a few chartfields.
2. **Check the usual causes:** filters in the legacy report (status, the related government units flag, transfer adjustments), different fiscal-year or cut-off dates, codes mapped to a different department (a reorganization or rename), a join that duplicates or drops rows, or unassigned codes.
3. **Find out which side is right** by tying both to the financial system of record. Our tie-out test already proves the new side matches the raw data, so the question is usually what the old report does differently.
4. **Fix it or document it.** If the new pipeline is wrong, fix it and add a test for that case. If the old report was wrong or used a different definition, document the difference and get sign-off from the department and the Controller's Office before going live.

## Optional: moving a teammate's change safely from development to production

- **Separate environments, same code.** *Implemented:* a `dev` target in `profiles.yml` builds into each developer's own schemas (`DEV_<user>_STAGING`, `DEV_<user>_MARTS`, …), while the `snowflake` (production) target writes to `STAGING`, `INTERMEDIATE` and `MARTS`; `macros/generate_schema_name.sql` enforces the split, so a developer's build can never overwrite production. *Next step:* a separate CI target and Snowflake role, and only the prod job's service user allowed to write to the prod schemas.
- **Every change is a pull request.** The teammate works on a branch and opens a PR on GitHub.
- **CI runs automatically on the PR.** It runs `dbt build` (models plus all tests, including the tie-out) against a throwaway CI schema. With `--select state:modified+ --defer`, it rebuilds only the changed models and everything downstream of them, reading unchanged models from production, so CI stays fast and cheap. A failing test blocks the merge.
- **Review.** A second person reviews the SQL and the CI result. For anything that changes reported numbers, the PR description includes a before/after comparison of department totals.
- **Merge, then deploy.** Merging to `main` is the only way into production: the scheduled Airflow job runs from `main`. If a release is bad, revert the PR and the next run restores the previous logic.
- **Data contracts.** Source tests and freshness checks catch upstream changes (a renamed column, a late feed) before they reach the marts.
