-- Every model writes an object with the suffix _dbt: models/silver/customer.sql -> silver.customer_dbt.
-- One central rule instead of an alias in every model; ref('customer') resolves to the right name.
{% macro generate_alias_name(custom_alias_name=none, node=none) -%}
    {%- if custom_alias_name -%}
        {{ custom_alias_name | trim }}
    {%- elif node.resource_type == 'model' -%}
        {{ node.name }}_dbt
    {%- else -%}
        {{ node.name }}
    {%- endif -%}
{%- endmacro %}
