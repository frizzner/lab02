CREATE SCHEMA IF NOT EXISTS lab02;
REVOKE ALL ON SCHEMA lab02 FROM PUBLIC, anon, authenticated;

CREATE MATERIALIZED VIEW IF NOT EXISTS lab02.mv_monthly_sales AS
WITH line_totals AS (
    SELECT date_trunc('month', o.order_date)::date AS sale_month,
           p.category_id, o.ship_region_id AS region_id, o.order_id,
           SUM(i.quantity * i.unit_price * (1 - COALESCE(i.discount, 0))) AS net_value
    FROM public.orders o
    JOIN public.order_items i USING (order_id)
    JOIN public.products p USING (product_id)
    WHERE o.order_status = 'delivered' AND o.order_date IS NOT NULL
    GROUP BY 1, 2, 3, 4
)
SELECT sale_month, category_id, region_id, ROUND(SUM(net_value), 2) AS total_revenue,
       COUNT(*) AS orders_count, ROUND(AVG(net_value), 2) AS avg_order_value
FROM line_totals
GROUP BY sale_month, category_id, region_id
WITH NO DATA;

CREATE INDEX IF NOT EXISTS idx_lab02_month_region
    ON lab02.mv_monthly_sales (sale_month, region_id);
CREATE INDEX IF NOT EXISTS idx_lab02_category_month
    ON lab02.mv_monthly_sales (category_id, sale_month);
REFRESH MATERIALIZED VIEW lab02.mv_monthly_sales;

CREATE OR REPLACE PROCEDURE lab02.sales_for_month(
    IN month_input date, IN category_input integer, INOUT summary jsonb
)
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog
AS $lab$
BEGIN
    IF month_input IS NULL THEN
        RAISE EXCEPTION 'Specify a month' USING ERRCODE = '22023';
    END IF;
    SELECT jsonb_build_object(
        'month', date_trunc('month', month_input)::date,
        'category_id', category_input,
        'groups', COUNT(*),
        'total_revenue', COALESCE(SUM(total_revenue), 0)
    )
    INTO summary
    FROM lab02.mv_monthly_sales
    WHERE sale_month = date_trunc('month', month_input)::date
      AND (category_input IS NULL OR category_id = category_input);
END;
$lab$;
REVOKE EXECUTE ON PROCEDURE lab02.sales_for_month(date, integer, jsonb)
    FROM PUBLIC, anon, authenticated;

-- 1.1 Товари з категоріями та постачальниками
-- INNER JOIN повертає товари з обома пов’язаними записами.
SELECT p.product_id, p.product_name, c.category_name, s.company_name, p.unit_price
FROM public.products p
JOIN public.categories c USING (category_id)
JOIN public.suppliers s USING (supplier_id)
ORDER BY c.category_name, p.product_name, p.product_id;

-- 1.2 Усі клієнти й кількість замовлень
-- LEFT JOIN зберігає клієнтів без замовлень. COUNT рахує тільки ненульові ID замовлень.
SELECT c.customer_id, c.contact_name, c.customer_type, r.region_name,
       COUNT(o.order_id) AS order_count
FROM public.customers c
LEFT JOIN public.orders o USING (customer_id)
LEFT JOIN public.regions r ON r.region_id = c.region_id
GROUP BY c.customer_id, c.contact_name, c.customer_type, r.region_name
ORDER BY order_count DESC, c.customer_id;

-- 1.3 Деталі замовлень із п’яти таблиць
-- Один рядок відповідає товарній позиції. Сума враховує кількість і знижку.
SELECT o.order_id, o.order_date, c.contact_name,
       e.last_name AS employee, p.product_name, i.quantity,
       ROUND(i.quantity * i.unit_price * (1 - COALESCE(i.discount, 0)), 2) AS net_amount
FROM public.orders o
JOIN public.customers c USING (customer_id)
JOIN public.employees e USING (employee_id)
JOIN public.order_items i USING (order_id)
JOIN public.products p USING (product_id)
ORDER BY o.order_date, o.order_id, i.order_item_id;

-- 2.1 Статистика товарів за категоріями
-- COUNT, AVG, MIN і MAX відображають розмір і діапазон каталогу. Категорії без товарів мають нульовий лічильник.
SELECT c.category_name, COUNT(p.product_id) AS product_count,
       ROUND(AVG(p.unit_price), 2) AS avg_price,
       MIN(p.unit_price) AS min_price, MAX(p.unit_price) AS max_price
FROM public.categories c
LEFT JOIN public.products p USING (category_id)
GROUP BY c.category_id, c.category_name
ORDER BY product_count DESC, c.category_id;

-- 2.2 Доставлені продажі за регіонами
-- Регіон визначено за адресою доставки. HAVING залишає групи з виручкою понад 50 000 грн.
SELECT COALESCE(r.region_name, 'Не вказано') AS region_name,
       COUNT(DISTINCT o.order_id) AS delivered_orders,
       ROUND(SUM(i.quantity * i.unit_price * (1 - COALESCE(i.discount, 0))), 2) AS revenue
FROM public.orders o
JOIN public.order_items i USING (order_id)
LEFT JOIN public.regions r ON r.region_id = o.ship_region_id
WHERE o.order_status = 'delivered'
GROUP BY r.region_id, r.region_name
HAVING SUM(i.quantity * i.unit_price * (1 - COALESCE(i.discount, 0))) > 50000
ORDER BY revenue DESC, r.region_id NULLS LAST;

-- 2.3 Постачальники з понад двома товарами
-- HAVING залишає постачальників, що представлені щонайменше трьома товарами.
SELECT s.company_name, COUNT(*) AS product_count
FROM public.suppliers s
JOIN public.products p USING (supplier_id)
GROUP BY s.supplier_id, s.company_name
HAVING COUNT(*) > 2
ORDER BY product_count DESC, s.supplier_id;

-- 3.1 Товари дорожчі за середнє у своїй категорії
-- Корельований підзапит шукає середню ціну для категорії поточного товару.
SELECT p.product_name, p.unit_price, c.category_name
FROM public.products p
JOIN public.categories c USING (category_id)
WHERE p.unit_price > (
    SELECT AVG(peer.unit_price)
    FROM public.products peer
    WHERE peer.category_id = p.category_id
)
ORDER BY c.category_name, p.unit_price DESC, p.product_id;

-- 3.2 Клієнти із замовленнями 2024 року
-- IN залишає тих, хто має хоча б одне замовлення у вказаному році.
SELECT c.customer_id, c.contact_name, c.city
FROM public.customers c
WHERE c.customer_id IN (
    SELECT o.customer_id
    FROM public.orders o
    WHERE o.order_date >= DATE '2024-01-01'
      AND o.order_date < DATE '2025-01-01'
)
ORDER BY c.customer_id;

-- 3.3 Кількість проданих одиниць для кожного товару
-- Підзапит у SELECT підсумовує продані одиниці лише для доставлених замовлень.
SELECT p.product_id, p.product_name,
       COALESCE((
           SELECT SUM(i.quantity)
           FROM public.order_items i
           JOIN public.orders o USING (order_id)
           WHERE i.product_id = p.product_id AND o.order_status = 'delivered'
       ), 0) AS units_sold
FROM public.products p
ORDER BY units_sold DESC, p.product_id;

-- 3.4 Товари з доставленими продажами
-- EXISTS перевіряє наявність хоча б однієї відповідної товарної позиції.
SELECT p.product_id, p.product_name
FROM public.products p
WHERE EXISTS (
    SELECT 1
    FROM public.order_items i
    JOIN public.orders o USING (order_id)
    WHERE i.product_id = p.product_id AND o.order_status = 'delivered'
)
ORDER BY p.product_id;

-- 4.1 RIGHT JOIN для категорій і товарів
-- Правий бік зберігає всі категорії, включно з порожніми.
SELECT c.category_name, COUNT(p.product_id) AS products_count,
       ROUND(AVG(p.unit_price), 2) AS avg_price
FROM public.products p
RIGHT JOIN public.categories c USING (category_id)
GROUP BY c.category_id, c.category_name
ORDER BY products_count DESC, c.category_id;

-- 4.2 Працівники та їхні керівники
-- Self-join зіставляє reports_to з ID керівника. Працівники без керівника залишаються в результаті.
SELECT e.employee_id, e.first_name || ' ' || e.last_name AS employee,
       e.title AS employee_title, m.first_name || ' ' || m.last_name AS manager,
       m.title AS manager_title
FROM public.employees e
LEFT JOIN public.employees m ON m.employee_id = e.reports_to
ORDER BY m.last_name NULLS LAST, e.last_name, e.employee_id;

-- 4.3 FULL OUTER JOIN для планування доставки
-- Зіставлено всі області й усі доставки. Області без доставок залишаються, як і доставки без області.
SELECT COALESCE(r.region_name, 'Область не визначено') AS region_name,
       COUNT(o.order_id) AS delivered,
       CASE WHEN r.region_id IS NULL THEN 'Без регіону'
            WHEN COUNT(o.order_id) = 0 THEN 'Без доставки'
            ELSE 'Є доставка' END AS coverage
FROM public.regions r
FULL OUTER JOIN (
    SELECT order_id, ship_region_id FROM public.orders WHERE order_status = 'delivered'
) o ON o.ship_region_id = r.region_id
GROUP BY r.region_id, r.region_name
ORDER BY delivered DESC, r.region_id NULLS LAST;

-- 4.4 Умовне з’єднання для доставлених замовлень
-- Статус у ON дозволяє підрахувати доставки, зберігаючи клієнтів без доставок.
SELECT c.customer_id, c.contact_name, COUNT(o.order_id) AS delivered
FROM public.customers c
LEFT JOIN public.orders o
       ON o.customer_id = c.customer_id AND o.order_status = 'delivered'
GROUP BY c.customer_id, c.contact_name
ORDER BY delivered DESC, c.customer_id;

-- 5.1 Ранги цін усередині категорій
-- RANK пропускає позиції після рівних цін, DENSE_RANK зберігає послідовність, ROW_NUMBER додає стабільний розподіл за ID.
SELECT p.product_id, p.product_name, c.category_name, p.unit_price,
       RANK() OVER price_order AS price_rank,
       DENSE_RANK() OVER price_order AS dense_rank,
       ROW_NUMBER() OVER (
           PARTITION BY p.category_id ORDER BY p.unit_price DESC, p.product_id
       ) AS row_num
FROM public.products p
JOIN public.categories c USING (category_id)
WINDOW price_order AS (PARTITION BY p.category_id ORDER BY p.unit_price DESC)
ORDER BY c.category_name, row_num;

-- 5.2 Попереднє та наступне замовлення клієнта
-- LAG і LEAD порівнюють сусідні дати після розбиття на клієнтів. ID розв’язує нічиї.
SELECT o.customer_id, o.order_id, o.order_date,
       LAG(o.order_date) OVER chronology AS previous_date,
       LEAD(o.order_date) OVER chronology AS next_date,
       o.order_date - LAG(o.order_date) OVER chronology AS days_since_previous
FROM public.orders o
WHERE o.customer_id IS NOT NULL AND o.order_date IS NOT NULL
WINDOW chronology AS (PARTITION BY o.customer_id ORDER BY o.order_date, o.order_id)
ORDER BY o.customer_id, o.order_date, o.order_id;

-- 6.1 Матеріалізовані місячні продажі
-- Збережено продажі за місяцем, категорією та регіоном доставки. Середнє дорівнює виручці групи, поділеній на кількість різних замовлень у групі.
SELECT sale_month, category_id, region_id, total_revenue, orders_count, avg_order_value
FROM lab02.mv_monthly_sales
ORDER BY sale_month, category_id, region_id NULLS LAST;

-- 6.2 Дерево підпорядкування через WITH RECURSIVE
-- Старт із працівників без керівника. Масив ID задає шлях і запобігає повтору вузла в гілці.
WITH RECURSIVE hierarchy AS (
    SELECT employee_id, first_name, last_name, reports_to, 0 AS depth,
           ARRAY[employee_id] AS id_path, concat_ws(' ', first_name, last_name) AS hierarchy_path
    FROM public.employees WHERE reports_to IS NULL
    UNION ALL
    SELECT e.employee_id, e.first_name, e.last_name, e.reports_to, h.depth + 1,
           h.id_path || e.employee_id, h.hierarchy_path || ' → ' || concat_ws(' ', e.first_name, e.last_name)
    FROM hierarchy h
    JOIN public.employees e ON e.reports_to = h.employee_id
    WHERE NOT (e.employee_id = ANY(h.id_path))
)
SELECT employee_id, hierarchy_path, reports_to, depth
FROM hierarchy
ORDER BY id_path;

-- 6.3 Параметризована процедура аналітики
-- Процедура отримує місяць і необов’язкову категорію. INOUT повертає JSON із підсумком.
CALL lab02.sales_for_month(DATE '2024-01-01', 1, NULL);

-- П.1 Топ-5 товарів у категорії через вікно
-- ROW_NUMBER дає п’ять позицій, а ID забезпечує стабільний порядок за однакових цін.
WITH ranked AS (
    SELECT product_id, category_id, product_name, unit_price,
           ROW_NUMBER() OVER (PARTITION BY category_id ORDER BY unit_price DESC, product_id) AS pos
    FROM public.products WHERE category_id IS NOT NULL
)
SELECT product_id, category_id, product_name, unit_price
FROM ranked WHERE pos <= 5
ORDER BY category_id, unit_price DESC, product_id;

-- П.2 Топ-5 товарів у категорії через підзапит
-- Товар потрапляє у вибірку, якщо його випереджають менш ніж п’ять товарів категорії.
SELECT p.product_id, p.category_id, p.product_name, p.unit_price
FROM public.products p
WHERE p.category_id IS NOT NULL AND (
    SELECT COUNT(*) FROM public.products peer
    WHERE peer.category_id = p.category_id
      AND (peer.unit_price > p.unit_price OR
           (peer.unit_price = p.unit_price AND peer.product_id < p.product_id))
) < 5
ORDER BY p.category_id, p.unit_price DESC, p.product_id;
