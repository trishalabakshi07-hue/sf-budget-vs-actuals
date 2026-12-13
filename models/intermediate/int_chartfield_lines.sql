-- Budget and actuals stacked into one shape. Used to build the dimensions
-- (so both datasets share the same dimension members) and the fact table.

{% set chartfields %}
    fiscal_year, revenue_or_spending,
    organization_group_code, organization_group_name, department_code, department_name, program_code, program_name,
    character_code, character_name, object_code, object_name, sub_object_code, sub_object_name,
    fund_type_code, fund_type_name, fund_code, fund_name, fund_category_code, fund_category_name,
    is_related_govt_unit, data_as_of
{% endset %}

select {{ chartfields }}, budget_amount, cast(0 as decimal(18, 2)) as actual_amount, 'budget' as source_dataset
from {{ ref('stg_budget') }}

union all

select {{ chartfields }}, cast(0 as decimal(18, 2)) as budget_amount, actual_amount, 'actuals' as source_dataset
from {{ ref('stg_actuals') }}
