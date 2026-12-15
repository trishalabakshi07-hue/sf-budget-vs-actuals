-- =====================================================================
-- Step 1: run BEFORE dbt. Warehouses, database, raw tables, load.
-- Run in a Snowsight worksheet as ACCOUNTADMIN (trial) or SYSADMIN.
-- =====================================================================
use role accountadmin;

-- ---------- Compute: small, auto-suspending ----------
create warehouse if not exists transform_xs_wh
    warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;

create resource monitor if not exists finance_monthly with credit_quota = 20
    triggers on 80 percent do notify on 100 percent do suspend;
alter warehouse transform_xs_wh set resource_monitor = finance_monthly;

-- ---------- Storage ----------
create database if not exists finance;
create schema if not exists finance.raw;
create schema if not exists finance.governance;
create schema if not exists finance.public_share;

-- ---------- dbt service role ----------
create role if not exists transformer;
grant usage on warehouse transform_xs_wh to role transformer;
grant usage, create schema on database finance to role transformer;
grant usage on schema finance.raw to role transformer;
grant select on future tables in schema finance.raw to role transformer;
set my_user = current_user();
grant role transformer to user identifier($my_user);

use warehouse transform_xs_wh;
use schema finance.raw;

-- ---------- Raw tables: everything VARCHAR; typing happens in dbt staging ----------
-- Column names match the DataSF API field names (download via the /resource/ CSV
-- endpoint so the header uses these names, not the display names).
create or replace table finance.raw.budget (
    fiscal_year varchar, revenue_or_spending varchar, related_govt_unit varchar,   -- singular in this file
    organization_group_code varchar, organization_group varchar,
    department_code varchar, department varchar, program_code varchar, program varchar,
    character_code varchar, "CHARACTER" varchar, object_code varchar, "OBJECT" varchar,
    sub_object_code varchar, sub_object varchar,
    fund_type_code varchar, fund_type varchar, fund_code varchar, fund varchar,
    fund_category_code varchar, fund_category varchar,
    budget varchar, data_as_of varchar, data_loaded_at varchar,
    _loaded_at timestamp_ltz default current_timestamp()
);

create or replace table finance.raw.spending_and_revenue (
    fiscal_year varchar, revenue_or_spending varchar, related_govt_units varchar,
    organization_group_code varchar, organization_group varchar,
    department_code varchar, department varchar, program_code varchar, program varchar,
    character_code varchar, "CHARACTER" varchar, object_code varchar, "OBJECT" varchar,
    sub_object_code varchar, sub_object varchar,
    fund_type_code varchar, fund_type varchar, fund_code varchar, fund varchar,
    fund_category_code varchar, fund_category varchar,
    amount varchar, data_as_of varchar, data_loaded_at varchar,
    _loaded_at timestamp_ltz default current_timestamp()
);

-- ---------- Stage + file format ----------
create or replace file format finance.raw.csv_header
    type = csv parse_header = true field_optionally_enclosed_by = '"'
    empty_field_as_null = false trim_space = false
    error_on_column_count_mismatch = false;   -- tables have one extra column (_loaded_at)
create stage if not exists finance.raw.datasf_stage file_format = finance.raw.csv_header;

-- Upload the two CSVs to @finance.raw.datasf_stage
--   Snowsight: Data > Databases > FINANCE > RAW > Stages > DATASF_STAGE > + Files
--   or SnowSQL: put file://data/raw/*.csv @finance.raw.datasf_stage;
list @finance.raw.datasf_stage;

-- Check the headers BEFORE loading (should show fiscal_year, department_code, ...):
select column_name, type
from table(infer_schema(location => '@finance.raw.datasf_stage/budget.csv',
                        file_format => 'finance.raw.csv_header'));

-- ---------- Load (columns matched by header name; _loaded_at fills itself) ----------
copy into finance.raw.budget
    from @finance.raw.datasf_stage/budget.csv
    match_by_column_name = case_insensitive on_error = abort_statement;

copy into finance.raw.spending_and_revenue
    from @finance.raw.datasf_stage/spending_and_revenue.csv
    match_by_column_name = case_insensitive on_error = abort_statement;

-- ---------- Sanity checks ----------
select fiscal_year, revenue_or_spending, count(*) as rows_, sum(try_to_decimal(budget, 18, 2)) as total
from finance.raw.budget group by 1, 2 order by 1 desc, 2;

select fiscal_year, revenue_or_spending, count(*) as rows_, sum(try_to_decimal(amount, 18, 2)) as total
from finance.raw.spending_and_revenue group by 1, 2 order by 1 desc, 2;

-- Next: from the project folder, run
--   dbt debug --profiles-dir . --target snowflake
--   dbt build --profiles-dir . --target snowflake
-- then run 02_governance.sql.
