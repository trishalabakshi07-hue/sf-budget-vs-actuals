{#- Re-grant consumer access on every rebuild (CREATE OR REPLACE drops grants).
    Production Snowflake only: dev schemas and DuckDB get no consumer grants. -#}
{%- set consumer_grants = {'select': ['DEPT_FINANCE']} if target.name == 'snowflake' else {} -%}
{%- set hooks = [] -%}
{%- if target.name == 'snowflake' and var('apply_policies', false) -%}
  {%- do hooks.append("alter table {{ this }} add row access policy finance.governance.rap_department on (department_code)") -%}
{%- endif -%}
{{ config(post_hook=hooks, grants=consumer_grants) }}

-- Wide, dashboard-friendly detail: the fact joined to all three hierarchies.
-- Carries department_code on every row so a Snowflake row access policy can
-- restrict department finance staff to their own department.

select
    f.budget_vs_actuals_key,
    f.fiscal_year,
    f.is_fiscal_year_complete,
    f.revenue_or_spending,
    f.budget_scope,
    o.organization_group_code, o.organization_group_name,
    o.department_code,         o.department_name,
    o.program_code,            o.program_name,
    a.character_code,          a.character_name,
    a.object_code,             a.object_name,
    a.sub_object_code,         a.sub_object_name,
    fd.fund_type_code,         fd.fund_type_name,
    fd.fund_code,              fd.fund_name,
    fd.fund_category_code,     fd.fund_category_name,
    f.budget_amount,
    f.actual_amount,
    f.variance_amount,
    f.is_variance_favorable,
    f.pct_of_budget_used
from {{ ref('fct_budget_vs_actuals') }} f
inner join {{ ref('dim_organization') }} o  using (organization_key)
inner join {{ ref('dim_account') }}      a  using (account_key)
inner join {{ ref('dim_fund') }}         fd using (fund_key)
