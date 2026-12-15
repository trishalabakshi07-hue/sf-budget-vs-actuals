-- =====================================================================
-- Step 4 (optional): permissions for the Airflow pipeline.
-- Airflow loads RAW as LOADER and runs dbt as TRANSFORMER, so each job
-- can only touch what it needs.
-- =====================================================================
use role accountadmin;

create role if not exists loader;
grant usage on warehouse transform_xs_wh to role loader;
grant usage on database finance to role loader;
grant usage, create table on schema finance.raw to role loader;
grant usage on stage finance.raw.datasf_s3_stage to role loader;
grant usage on file format finance.raw.csv_header to role loader;
grant usage on integration s3_datasf to role loader;

-- ALTER TABLE ... SWAP WITH needs ownership of both tables.
-- COPY CURRENT GRANTS keeps TRANSFORMER's SELECT on them.
grant ownership on table finance.raw.budget               to role loader copy current grants;
grant ownership on table finance.raw.spending_and_revenue to role loader copy current grants;

-- Tables LOADER creates (the *_load tables that get swapped in) must stay readable by dbt.
grant select on future tables in schema finance.raw to role transformer;

-- The person or service user Airflow connects as.
set my_user = current_user();
grant role loader to user identifier($my_user);
