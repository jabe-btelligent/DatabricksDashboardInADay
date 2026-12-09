-- Silver: loyalty_card (business object)
-- Loyalty program cards with decoded tier names. A customer can own more than one card over
-- time (e.g. a lost card is replaced), so this table is NOT unique per customer.
--
-- dbt variant – materialization: view (default of the silver folder in dbt_project.yml).
--   Small master data: a view stores nothing and is always up to date.

WITH crm_loyalty_cards AS (
    SELECT *
    FROM {{ ref('crm_loyalty_cards') }}
)
SELECT
    card_no,
    CAST(customer_id AS INT)                                              AS customer_id,
    DECODE(tier_code, 'B', 'Bronze', 'S', 'Silver', 'G', 'Gold', 'Unknown') AS loyalty_tier,
    CAST(enrolled_on AS DATE)                                             AS enrolled_on,
    CAST(cancelled_on AS DATE)                                            AS cancelled_on,
    cancelled_on IS NULL                                                  AS is_active
FROM crm_loyalty_cards
