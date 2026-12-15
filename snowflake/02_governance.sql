-- =====================================================================
-- Step 3: run AFTER `dbt build --target snowflake` (the marts must exist).
-- Roles, row access policy, secure public view, future PII masking.
-- =====================================================================
use role accountadmin;
use warehouse transform_xs_wh;

-- ---------- Consumer roles (in production: granted to IdP groups via SCIM) ----------
create role if not exists public_reader;        -- public dashboard / open data
create role if not exists dept_finance;         -- department finance staff
create role if not exists controller_analyst;   -- Controller's Office, all departments
grant role public_reader to role dept_finance;
grant role dept_finance  to role controller_analyst;

create warehouse if not exists bi_xs_wh
    warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;
grant usage on warehouse bi_xs_wh to role public_reader;
grant usage on database finance to role public_reader;

-- ---------- Entitlements: which role/group may see which department ----------
create table if not exists finance.governance.department_access (
    role_name varchar, department_code varchar
);
-- example: one role per department
create role if not exists dept_finance_pol;
grant role dept_finance to role dept_finance_pol;
insert into finance.governance.department_access values ('DEPT_FINANCE_POL', 'POL');

-- ---------- Row access policy: own department only ----------
create or replace row access policy finance.governance.rap_department
as (dept varchar) returns boolean ->
    is_role_in_session('CONTROLLER_ANALYST')
    or is_role_in_session('TRANSFORMER')
    or exists (
        select 1 from finance.governance.department_access a
        where is_role_in_session(a.role_name) and a.department_code = dept
    );

alter table finance.marts.mart_budget_vs_actuals_detail
    add row access policy finance.governance.rap_department on (department_code);
-- No policy on mart_department_budget_vs_actuals: department totals are public anyway.
-- dbt recreates tables on each run, which drops attached policies, so the project
-- re-attaches this one with a post-hook (see models/marts/_marts.yml).

-- dbt runs as TRANSFORMER and re-attaches this policy after every rebuild (post-hook on
-- mart_budget_vs_actuals_detail). Attaching a policy needs APPLY on the policy plus
-- ownership of the table, which TRANSFORMER has because it creates the table.
grant usage on schema finance.governance to role transformer;
grant apply on row access policy finance.governance.rap_department to role transformer;

-- Consumer access to the marts. dbt rebuilds tables with CREATE OR REPLACE, which drops
-- grants, so the SELECT grants are declared in the models (grants config) and re-applied
-- by dbt on every build. The two lines below cover the first build only.
grant usage on schema finance.marts to role dept_finance;
grant select on table finance.marts.mart_budget_vs_actuals_detail     to role dept_finance;
grant select on table finance.marts.mart_department_budget_vs_actuals to role dept_finance;

-- ---------- Public: department totals only, through a secure view ----------
-- Built on the department-level mart only, so detail rows can never leak through it.
-- budget_scope stays in the view: the mart has one row per scope, so without it the
-- public would see several unlabeled rows for the same department and year.
-- Filter budget_scope = 'Annual operating' for the like-for-like comparison.
create or replace secure view finance.public_share.department_budget_vs_actuals as
select fiscal_year, is_fiscal_year_complete, revenue_or_spending, budget_scope,
       organization_group_name, department_code, department_name,
       budget_amount, actual_amount, variance_amount, pct_of_budget_used
from finance.marts.mart_department_budget_vs_actuals;
grant usage on schema finance.public_share to role public_reader;
grant select on view finance.public_share.department_budget_vs_actuals to role public_reader;

-- ---------- Check that rebuilds keep access ----------
-- After any `dbt build --target snowflake --vars '{apply_policies: true}'`, run:
--   show grants on table finance.marts.mart_budget_vs_actuals_detail;         -- SELECT to DEPT_FINANCE
--   select * from table(information_schema.policy_references(
--       ref_entity_name => 'finance.marts.mart_budget_vs_actuals_detail', ref_entity_domain => 'table'));

-- ---------- Test it ----------
-- use role dept_finance_pol;   select distinct department_code from finance.marts.mart_budget_vs_actuals_detail;  -- POL only
-- use role controller_analyst; select count(distinct department_code) from finance.marts.mart_budget_vs_actuals_detail;  -- all
-- use role public_reader;      select * from finance.public_share.department_budget_vs_actuals limit 10;

-- ---------- Later: HR / payroll ----------
create tag if not exists finance.governance.pii_level allowed_values 'employee_id', 'name', 'compensation';
create or replace masking policy finance.governance.mask_pii as (v varchar) returns varchar ->
    case when is_role_in_session('HR_ANALYST') then v else '***MASKED***' end;
alter tag finance.governance.pii_level set masking policy finance.governance.mask_pii;
-- Access reviews: snowflake.account_usage.grants_to_users / grants_to_roles (quarterly);
-- audits: snowflake.account_usage.access_history on tagged columns.
