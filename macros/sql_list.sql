{# ['A','B'] -> ('A', 'B') for use in an IN clause. #}
{% macro sql_list(values) -%}
    ({% for v in values %}'{{ v }}'{% if not loop.last %}, {% endif %}{% endfor %})
{%- endmacro %}
