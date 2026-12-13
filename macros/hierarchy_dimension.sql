{#
  Builds a 3-level chartfield hierarchy dimension from the unioned chartfield
  lines, so Organization, Account and Fund dimensions share one implementation.

  levels: list of (prefix) names, top to bottom, e.g.
          ['organization_group', 'department', 'program']
          Each prefix must have <prefix>_code and <prefix>_name columns.

  Rules:
  * Grain = one row per distinct full code path (top|mid|leaf). Leaf codes are
    not assumed to be globally unique, so the key is built from the whole path.
  * Names: when a code was renamed, every year reports under its MOST RECENT
    name (latest fiscal year, then latest data_as_of). Old names stay findable
    in the staging models.
#}
{% macro hierarchy_dimension(key_name, levels) %}
with lines as (
    select * from {{ ref('int_chartfield_lines') }}
),

paths as (
    select distinct
        {% for l in levels %}{{ l }}_code{% if not loop.last %}, {% endif %}{% endfor %}
    from lines
),

{% for l in levels %}
{{ l }}_latest_name as (
    select {{ l }}_code, {{ l }}_name
    from (
        select
            {{ l }}_code,
            {{ l }}_name,
            row_number() over (
                partition by {{ l }}_code
                order by fiscal_year desc, data_as_of desc, {{ l }}_name
            ) as rn
        from lines
    ) ranked
    where rn = 1
){% if not loop.last %},{% endif %}
{% endfor %}

select
    {{ hierarchy_key(levels) }} as {{ key_name }},
    {% for l in levels %}
    {{ l }}_code,
    {{ l }}_latest_name.{{ l }}_name{% if not loop.last %},{% endif %}
    {% endfor %}
from paths p
{% for l in levels %}
left join {{ l }}_latest_name using ({{ l }}_code)
{% endfor %}
{% endmacro %}


{# The same expression, used by the fact table to compute matching keys. #}
{% macro hierarchy_key(levels) -%}
    {%- set cols = [] -%}{%- for l in levels %}{%- do cols.append(l ~ '_code') -%}{%- endfor -%}
    {{ surrogate_key(cols) }}
{%- endmacro %}

{# md5 over '|'-joined text values; works the same in DuckDB and Snowflake. #}
{% macro surrogate_key(cols) -%}
    md5({% for c in cols %}coalesce(cast({{ c }} as varchar), '') {% if not loop.last %}|| '|' || {% endif %}{% endfor %})
{%- endmacro %}
