# Sections 2–4: short answers

## 2. Keeping it current

**Loading only what changed.** The source has no reliable change flag, so `data_as_of` can't be trusted to catch every change: it misses deletes, and it misses in-place edits that don't touch the timestamp. Instead:
- Every day, pull **only the open window**: the current fiscal year plus prior years that can still be adjusted (usually 1–2 years back). Closed years are loaded once and frozen. This keeps the daily pull small.
- Land each day's pull in `raw` as a full snapshot of that window, tagged with `_loaded_at`. Then **`MERGE` into the history table keyed on a row hash** of all chartfields plus the amount:
  - The hash appears in both old and new: unchanged, so nothing to do.
  - The hash is new: insert it.
  - The hash is missing from the new snapshot but was in the window: **delete**. Use a soft delete (`is_deleted`, `deleted_at`) so the change can be audited.
- **Renamed codes** need no special handling. Facts join on *codes*, never names, and the dimension shows each code's most recent name (see the `hierarchy_dimension` macro). If a code itself is re-mapped (for example, program A moves to department B), a small seeded **crosswalk table** applies the mapping in staging.
- In dbt: snapshots or an `incremental` model with `incremental_strategy='merge'` on the window. Each run also checks that window totals still match the source.

**Keeping Snowflake costs low.**
- Use XS warehouses with `auto_suspend = 60`, separate ones for load, transform and BI, and a **resource monitor** that alerts at 80% of the credit quota and suspends at 100%.
- Rebuild incrementally, touching only the open fiscal years. Closed years are tables that never get recomputed.
- Build views for staging and tables only for the marts. Most dashboard queries hit the small department mart, not the detail table.
- Run once a day, after the source refresh, not on a fixed interval.

**Knowing quickly when something is wrong.**
- **dbt source freshness**: warn if the raw data is more than 2 days old, error after 4.
- **Tests block publishing.** Tie-out to raw, no rows lost in staging, not-null, uniqueness and relationship tests all run before the marts are swapped in. Running `dbt build` with failures stops the downstream models, so yesterday's good numbers stay up.
- **Anomaly checks:** a department's total moving more than X% day over day in a *closed* year, or a sudden spike in row counts or in the Unassigned bucket.
- Alerts go to the team channel or on-call through the orchestrator, plus a "data as of" date shown on the dashboard so users can see how current it is.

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
