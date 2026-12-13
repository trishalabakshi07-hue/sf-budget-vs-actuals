-- Grain: one row per fiscal year x revenue/spending x program x sub-object x fund category x budget scope
--        (the lowest level both datasets share), for in-scope fiscal years.
--
-- Budget and actuals are aggregated to the same grain BEFORE combining, so a
-- chartfield with budget but no spending (or spending with no budget) still
-- appears, with the missing side as 0. Revenue and spending stay on separate rows.

{% set org  = ['organization_group', 'department', 'program'] %}
{% set acct = ['character', 'object', 'sub_object'] %}
{% set fund = ['fund_type', 'fund', 'fund_category'] %}

with lines as (
    select l.*
    from {{ ref('int_chartfield_lines') }} l
    inner join {{ ref('int_fiscal_years') }} fy using (fiscal_year)
),

aggregated as (
    select
        fiscal_year,
        revenue_or_spending,
        {{ hierarchy_key(org) }}   as organization_key,
        {{ hierarchy_key(acct) }}  as account_key,
        {{ hierarchy_key(fund) }}  as fund_key,
        -- Which dollars can fairly be compared with the annual budget:
        case
            when is_related_govt_unit
              or fund_type_code in {{ sql_list(var('outside_budget_fund_types')) }}
                then 'Outside annual budget'
            when character_code in {{ sql_list(var('transfer_and_reserve_characters')) }}
                then 'Transfers and reserves'
            when character_code in {{ sql_list(var('debt_service_characters')) }}
                then 'Debt service'
            when fund_category_code in {{ sql_list(var('annual_fund_categories')) }}
                then 'Annual operating'
            else 'Projects, grants and other'
        end                        as budget_scope,
        sum(budget_amount)         as budget_amount,
        sum(actual_amount)         as actual_amount
    from lines
    group by 1, 2, 3, 4, 5, 6
)

select
    {{ surrogate_key(['a.fiscal_year', 'a.revenue_or_spending', 'a.organization_key', 'a.account_key', 'a.fund_key', 'a.budget_scope']) }} as budget_vs_actuals_key,
    a.fiscal_year,
    fy.is_complete                                         as is_fiscal_year_complete,
    a.revenue_or_spending,
    a.organization_key,
    a.account_key,
    a.fund_key,
    a.budget_scope,
    a.budget_amount,
    a.actual_amount,
    -- Variance is always actual minus budget, so the sign means the same thing
    -- everywhere: positive = more than budgeted. Whether that is GOOD depends on
    -- the side (over-spending is bad, over-collecting revenue is good).
    a.actual_amount - a.budget_amount                      as variance_amount,
    case
        when a.revenue_or_spending = 'Spending' then a.actual_amount <= a.budget_amount
        else a.actual_amount >= a.budget_amount
    end                                                    as is_variance_favorable,
    a.actual_amount / nullif(a.budget_amount, 0)           as pct_of_budget_used
from aggregated a
inner join {{ ref('int_fiscal_years') }} fy using (fiscal_year)
