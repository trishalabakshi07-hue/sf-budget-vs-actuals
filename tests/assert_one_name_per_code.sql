-- The dimensions pick ONE name per code (its most recent). That is only right if,
-- within a fiscal year, a code never carries two different names (for example, a
-- shared program code like OPR named differently by two departments).
-- Renames ACROSS years are fine and expected. Returns rows only if the assumption breaks.

{% set levels = ['organization_group', 'department', 'program', 'character', 'object',
                 'sub_object', 'fund_type', 'fund', 'fund_category'] %}

{% for l in levels %}
select '{{ l }}' as level, fiscal_year, {{ l }}_code as code, count(distinct {{ l }}_name) as names
from {{ ref('int_chartfield_lines') }}
group by fiscal_year, {{ l }}_code
having count(distinct {{ l }}_name) > 1
{% if not loop.last %}union all{% endif %}
{% endfor %}
