{{ config(materialized='view') }}

-- One row per raw budget line, typed and cleaned. Includes next year's adopted
-- budget (fiscal years after the current one are filtered out downstream). No rows are dropped here:
-- filtering decisions belong downstream, where they are visible and tested.

with source as (
    select * from {{ source('raw', 'budget') }}
)

select
    cast(trim(fiscal_year) as integer)                         as fiscal_year,
    case lower(trim(revenue_or_spending))
        when 'spending' then 'Spending'
        when 'revenue'  then 'Revenue'
    end                                                        as revenue_or_spending,

    {{ clean_code('organization_group_code') }}                as organization_group_code,
    {{ clean_name('organization_group') }}                     as organization_group_name,
    {{ clean_code('department_code') }}                        as department_code,
    {{ clean_name('department') }}                             as department_name,
    {{ clean_code('program_code') }}                           as program_code,
    {{ clean_name('program') }}                                as program_name,

    {{ clean_code('character_code') }}                         as character_code,
    {{ clean_name('"CHARACTER"') }}                            as character_name,
    {{ clean_code('object_code') }}                            as object_code,
    {{ clean_name('"OBJECT"') }}                               as object_name,
    {{ clean_code('sub_object_code') }}                        as sub_object_code,
    {{ clean_name('sub_object') }}                             as sub_object_name,

    {{ clean_code('fund_type_code') }}                         as fund_type_code,
    {{ clean_name('fund_type') }}                              as fund_type_name,
    {{ clean_code('fund_code') }}                              as fund_code,
    {{ clean_name('fund') }}                                   as fund_name,
    {{ clean_code('fund_category_code') }}                     as fund_category_code,
    {{ clean_name('fund_category') }}                          as fund_category_name,

    -- The source's related_govt_unit column repeats revenue_or_spending (a source
    -- defect), so it is not used. Budget lines are City appropriations by definition.
    false                                                      as is_related_govt_unit,
    {{ clean_amount('budget') }}                               as budget_amount,
    cast(data_as_of as timestamp)                              as data_as_of
from source
