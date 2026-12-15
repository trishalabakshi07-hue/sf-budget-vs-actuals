{#- Re-grant consumer access on every rebuild (CREATE OR REPLACE drops grants).
    Production Snowflake only: dev schemas and DuckDB get no consumer grants. -#}
{%- set consumer_grants = {'select': ['DEPT_FINANCE']} if target.name == 'snowflake' else {} -%}
{{ config(grants=consumer_grants) }}

-- Dashboard-ready rollup: one row per fiscal year x department x revenue/spending x budget scope.
-- This is the "department-level totals" layer (also the safe public grain).

select
    f.fiscal_year,
    f.is_fiscal_year_complete,
    f.revenue_or_spending,
    f.budget_scope,
    o.organization_group_code,
    o.organization_group_name,
    o.department_code,
    o.department_name,
    sum(f.budget_amount)                                         as budget_amount,
    sum(f.actual_amount)                                         as actual_amount,
    sum(f.actual_amount) - sum(f.budget_amount)                  as variance_amount,
    sum(f.actual_amount) / nullif(sum(f.budget_amount), 0)       as pct_of_budget_used
from {{ ref('fct_budget_vs_actuals') }} f
inner join {{ ref('dim_organization') }} o using (organization_key)
group by 1, 2, 3, 4, 5, 6, 7, 8
