-- =====================================================================
-- Output 1
-- =====================================================================
USE homewrecked_vintage;
SHOW TABLES;

-- =====================================================================
-- Output 2
-- =====================================================================
SELECT * FROM Item;

USE homewrecked_vintage;

-- =====================================================================
-- Output 3: Query 1: Which customers should receive a notification when a new item comes in?
-- Customer preference profile from purchase AND rental history, joined
-- to item attributes (era, style). One row per customer x era x style,
-- with interaction count, spend (Monetary), and days since last
-- interaction (Recency). Keeps customers with >= 2 total interactions.
-- Output feeds the cosine-similarity x RFM score s(c, v) in Python.
-- =====================================================================
SELECT
    h.Customer_ID,
    CONCAT(cu.First_Name, ' ', cu.Last_Name)            AS Customer_Name,
    i.Era,
    i.Style,
    COUNT(*)                                             AS Interactions,
    SUM(CASE WHEN h.Kind = 'purchase' THEN 1 ELSE 0 END) AS Purchases,
    SUM(CASE WHEN h.Kind = 'rental'   THEN 1 ELSE 0 END) AS Rentals,
    SUM(h.Amount)                                        AS Spend,
    DATEDIFF(CURDATE(), MAX(h.Event_Date))               AS Days_Since_Last
FROM (
    SELECT sa.Customer_ID, sli.Item_ID, sa.Sale_Date AS Event_Date,
           sli.Sale_Price AS Amount, 'purchase' AS Kind
    FROM Sale sa
    JOIN Sale_Line_Item sli ON sli.Sale_ID = sa.Sale_ID
    UNION ALL
    SELECT r.Customer_ID, r.Item_ID, r.Rental_Date,
           r.Rental_Rate, 'rental'
    FROM Rents r
) h
JOIN Customer cu ON cu.Customer_ID = h.Customer_ID
JOIN Item i      ON i.Item_ID      = h.Item_ID
WHERE h.Customer_ID IN (
    SELECT e.Customer_ID FROM (
        SELECT sa2.Customer_ID FROM Sale sa2
        JOIN Sale_Line_Item s2 ON s2.Sale_ID = sa2.Sale_ID
        UNION ALL
        SELECT r2.Customer_ID FROM Rents r2
    ) e
    GROUP BY e.Customer_ID
    HAVING COUNT(*) >= 2
)
GROUP BY h.Customer_ID, cu.First_Name, cu.Last_Name, i.Era, i.Style
ORDER BY h.Customer_ID, Interactions DESC;

-- =====================================================================
-- Output 4: Query 2: Which items should inspectors accept?
-- One row per accepted inventory item with its attributes (x), the
-- outcome Y = 1 if it sold within 90 days of stocking, the store's
-- margin if sold, and days on floor (T). Only items with a complete
-- 90-day window are kept (otherwise Y is not yet known), and only
-- inspectors with >= 3 accepted items. Output feeds the L1-regularized
-- logistic regression P(Y=1|x) in Python (scikit-learn).
-- =====================================================================
SELECT
    i.Item_ID,
    i.Item_Type,
    COALESCE(i.Brand, 'Unbranded')                                AS Brand,
    i.Era,
    i.Style,
    COALESCE(c.Fabric, 'N/A')                                     AS Fabric,
    ii.Initial_Price,
    it.Intake_Type,
    it.Inspector_ID,
    COALESCE(ca.Commission_Rate, 1.00)                            AS Store_Share,
    st.Date_Stocked,
    DATEDIFF(COALESCE(sa.Sale_Date, CURDATE()), st.Date_Stocked)  AS T_Days,
    CASE WHEN NOT EXISTS (
             SELECT 1 FROM Sale_Line_Item x
             JOIN Sale y ON y.Sale_ID = x.Sale_ID
             WHERE x.Item_ID = i.Item_ID
               AND DATEDIFF(y.Sale_Date, st.Date_Stocked) <= 90)
         THEN 0 ELSE 1 END                                        AS Y_Sold_90d,
    ROUND(COALESCE(sli.Sale_Price, 0)
          * COALESCE(ca.Commission_Rate, 1.00), 2)                AS Store_Margin
FROM Item i
JOIN Inventory_Item ii ON ii.Item_ID  = i.Item_ID
JOIN Intake it         ON it.Intake_ID = ii.Intake_ID
JOIN (SELECT Item_ID, MIN(Date_Stocked) AS Date_Stocked
      FROM Stocks GROUP BY Item_ID) st ON st.Item_ID = i.Item_ID
LEFT JOIN Clothing c             ON c.Item_ID  = i.Item_ID
LEFT JOIN Consignor_Agreement ca ON ca.Agreement_ID = ii.Agreement_ID
LEFT JOIN Sale_Line_Item sli     ON sli.Item_ID = i.Item_ID
LEFT JOIN Sale sa                ON sa.Sale_ID  = sli.Sale_ID
WHERE DATEDIFF(CURDATE(), st.Date_Stocked) >= 90
  AND it.Inspector_ID IN (
        SELECT it2.Inspector_ID
        FROM Intake it2
        JOIN Inventory_Item ii2 ON ii2.Intake_ID = it2.Intake_ID
        GROUP BY it2.Inspector_ID
        HAVING COUNT(*) >= 3)
ORDER BY it.Inspector_ID, i.Item_ID;
