# Лабораторна робота 2. Створення складних SQL запитів

## Загальна інформація

**Здобувач освіти:** Приступа Антон  
**Група:** ІПЗ-33  
**Обраний рівень складності:** 3

Роботу виконано на навчальній базі TechnoMart. У Supabase створено схему `lab02`, матеріалізоване представлення, два індекси й процедуру. SQL Editor виконав 20 вибірок у пакеті підрахунку рядків і окремий виклик процедури. Таблиці результатів і виміри планів для всіх завдань підготовлено під час окремого локального запуску PostgreSQL через PGlite.

[Повний SQL-скрипт](lab02-queries.sql) містить налаштування об’єктів і запити. Ролі `anon` та `authenticated` наявні в Supabase.

## Виконання завдань

### Рівень 1

#### 1. З’єднання таблиць

##### Завдання 1.1. Товари з категоріями та постачальниками

```sql
SELECT p.product_id, p.product_name, c.category_name, s.company_name, p.unit_price
FROM public.products p
JOIN public.categories c USING (category_id)
JOIN public.suppliers s USING (supplier_id)
ORDER BY c.category_name, p.product_name, p.product_id;
```

**Результат виконання:** 25 ряд.

![Фрагмент локального результату](results/query-1-1.png)

**Пояснення:** INNER JOIN повертає товари з обома пов’язаними записами.

**Складність:** Сканування товарів і довідників плюс сортування результату.

**Оптимізація:** Первинні ключі довідників уже індексовані. Фільтр категорії зробить корисним idx_products_category.

##### Завдання 1.2. Усі клієнти й кількість замовлень

```sql
SELECT c.customer_id, c.contact_name, c.customer_type, r.region_name,
       COUNT(o.order_id) AS order_count
FROM public.customers c
LEFT JOIN public.orders o USING (customer_id)
LEFT JOIN public.regions r ON r.region_id = c.region_id
GROUP BY c.customer_id, c.contact_name, c.customer_type, r.region_name
ORDER BY order_count DESC, c.customer_id;
```

**Результат виконання:** 15 ряд.

![Фрагмент локального результату](results/query-1-2.png)

**Пояснення:** LEFT JOIN зберігає клієнтів без замовлень. COUNT рахує тільки ненульові ID замовлень.

**Складність:** З’єднання клієнтів, замовлень і регіонів, агрегація та сортування груп.

**Оптимізація:** Для великої бази спочатку агрегувати замовлення за customer_id.

##### Завдання 1.3. Деталі замовлень із п’яти таблиць

```sql
SELECT o.order_id, o.order_date, c.contact_name,
       e.last_name AS employee, p.product_name, i.quantity,
       ROUND(i.quantity * i.unit_price * (1 - COALESCE(i.discount, 0)), 2) AS net_amount
FROM public.orders o
JOIN public.customers c USING (customer_id)
JOIN public.employees e USING (employee_id)
JOIN public.order_items i USING (order_id)
JOIN public.products p USING (product_id)
ORDER BY o.order_date, o.order_id, i.order_item_id;
```

**Результат виконання:** 47 ряд.

![Фрагмент локального результату](results/query-1-3.png)

**Пояснення:** Один рядок відповідає товарній позиції. Сума враховує кількість і знижку.

**Складність:** Обсяг результату визначають позиції замовлень. Далі виконуються чотири з’єднання й сортування.

**Оптимізація:** За вибірки за періодом фільтрувати orders до з’єднання. Наявні індекси на order_date та order_items.order_id.

#### 2. Агрегатні функції

##### Завдання 2.1. Статистика товарів за категоріями

```sql
SELECT c.category_name, COUNT(p.product_id) AS product_count,
       ROUND(AVG(p.unit_price), 2) AS avg_price,
       MIN(p.unit_price) AS min_price, MAX(p.unit_price) AS max_price
FROM public.categories c
LEFT JOIN public.products p USING (category_id)
GROUP BY c.category_id, c.category_name
ORDER BY product_count DESC, c.category_id;
```

**Результат виконання:** 10 ряд.

![Фрагмент локального результату](results/query-2-1.png)

**Пояснення:** COUNT, AVG, MIN і MAX відображають розмір і діапазон каталогу. Категорії без товарів мають нульовий лічильник.

**Складність:** Агрегація за категорією після з’єднання, сортування тільки груп.

**Оптимізація:** Якщо потрібна одна категорія, фільтрувати її до агрегації.

##### Завдання 2.2. Доставлені продажі за регіонами

```sql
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
```

**Результат виконання:** 5 ряд.

![Фрагмент локального результату](results/query-2-2.png)

**Пояснення:** Регіон визначено за адресою доставки. HAVING залишає групи з виручкою понад 50 000 грн.

**Складність:** Фільтр замовлень, з’єднання з позиціями, агрегація за регіонами й сортування.

**Оптимізація:** Селективний фільтр дати та наявні індекси можуть зменшити вхідні дані.

##### Завдання 2.3. Постачальники з понад двома товарами

```sql
SELECT s.company_name, COUNT(*) AS product_count
FROM public.suppliers s
JOIN public.products p USING (supplier_id)
GROUP BY s.supplier_id, s.company_name
HAVING COUNT(*) > 2
ORDER BY product_count DESC, s.supplier_id;
```

**Результат виконання:** 4 ряд.

![Фрагмент локального результату](results/query-2-3.png)

**Пояснення:** HAVING залишає постачальників, що представлені щонайменше трьома товарами.

**Складність:** З’єднання зі скануванням товарів, групування за постачальником і сортування.

**Оптимізація:** Для вибірки конкретного постачальника використовується індекс products.supplier_id.

#### 3. Базові підзапити

##### Завдання 3.1. Товари дорожчі за середнє у своїй категорії

```sql
SELECT p.product_name, p.unit_price, c.category_name
FROM public.products p
JOIN public.categories c USING (category_id)
WHERE p.unit_price > (
    SELECT AVG(peer.unit_price)
    FROM public.products peer
    WHERE peer.category_id = p.category_id
)
ORDER BY c.category_name, p.unit_price DESC, p.product_id;
```

**Результат виконання:** 14 ряд.

![Фрагмент локального результату](results/query-3-1.png)

**Пояснення:** Корельований підзапит шукає середню ціну для категорії поточного товару.

**Складність:** Підплан AVG може виконуватися на кожен товар. Без індексу можливий квадратичний обхід.

**Оптимізація:** Попередньо обчислити середні GROUP BY category_id і приєднати один раз.

##### Завдання 3.2. Клієнти із замовленнями 2024 року

```sql
SELECT c.customer_id, c.contact_name, c.city
FROM public.customers c
WHERE c.customer_id IN (
    SELECT o.customer_id
    FROM public.orders o
    WHERE o.order_date >= DATE '2024-01-01'
      AND o.order_date < DATE '2025-01-01'
)
ORDER BY c.customer_id;
```

**Результат виконання:** 15 ряд.

![Фрагмент локального результату](results/query-3-2.png)

**Пояснення:** IN залишає тих, хто має хоча б одне замовлення у вказаному році.

**Складність:** Вибірка замовлень за датою та напівз’єднання з клієнтами.

**Оптимізація:** Напіввідкритий інтервал дозволяє використати індекс дати без обчислення функції над стовпцем.

##### Завдання 3.3. Кількість проданих одиниць для кожного товару

```sql
SELECT p.product_id, p.product_name,
       COALESCE((
           SELECT SUM(i.quantity)
           FROM public.order_items i
           JOIN public.orders o USING (order_id)
           WHERE i.product_id = p.product_id AND o.order_status = 'delivered'
       ), 0) AS units_sold
FROM public.products p
ORDER BY units_sold DESC, p.product_id;
```

**Результат виконання:** 25 ряд.

![Фрагмент локального результату](results/query-3-3.png)

**Пояснення:** Підзапит у SELECT підсумовує продані одиниці лише для доставлених замовлень.

**Складність:** Підплан для кожного товару обробляє його позиції замовлень.

**Оптимізація:** Використати попередню агрегацію за product_id, якщо виконання підплану стає дорогим.

##### Завдання 3.4. Товари з доставленими продажами

```sql
SELECT p.product_id, p.product_name
FROM public.products p
WHERE EXISTS (
    SELECT 1
    FROM public.order_items i
    JOIN public.orders o USING (order_id)
    WHERE i.product_id = p.product_id AND o.order_status = 'delivered'
)
ORDER BY p.product_id;
```

**Результат виконання:** 21 ряд.

![Фрагмент локального результату](results/query-3-4.png)

**Пояснення:** EXISTS перевіряє наявність хоча б однієї відповідної товарної позиції.

**Складність:** Напівз’єднання може зупинити пошук після першого збігу.

**Оптимізація:** Індекс order_items.product_id допомагає при вибірковій перевірці товара.

### Рівень 2

#### 4. Складні з’єднання

##### Завдання 4.1. RIGHT JOIN для категорій і товарів

```sql
SELECT c.category_name, COUNT(p.product_id) AS products_count,
       ROUND(AVG(p.unit_price), 2) AS avg_price
FROM public.products p
RIGHT JOIN public.categories c USING (category_id)
GROUP BY c.category_id, c.category_name
ORDER BY products_count DESC, c.category_id;
```

**Результат виконання:** 10 ряд.

![Фрагмент локального результату](results/query-4-1.png)

**Пояснення:** Правий бік зберігає всі категорії, включно з порожніми.

**Складність:** Сканування товарів і категорій, агрегація та сортування.

**Оптимізація:** Фільтрувати за потрібною категорією або попередньо агрегувати товари.

##### Завдання 4.2. Працівники та їхні керівники

```sql
SELECT e.employee_id, e.first_name || ' ' || e.last_name AS employee,
       e.title AS employee_title, m.first_name || ' ' || m.last_name AS manager,
       m.title AS manager_title
FROM public.employees e
LEFT JOIN public.employees m ON m.employee_id = e.reports_to
ORDER BY m.last_name NULLS LAST, e.last_name, e.employee_id;
```

**Результат виконання:** 8 ряд.

![Фрагмент локального результату](results/query-4-2.png)

**Пояснення:** Self-join зіставляє reports_to з ID керівника. Працівники без керівника залишаються в результаті.

**Складність:** Два доступи до employees, з’єднання і сортування.

**Оптимізація:** Первинний ключ достатній для пошуку керівника одного працівника.

##### Завдання 4.3. FULL OUTER JOIN для планування доставки

```sql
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
```

**Результат виконання:** 25 ряд.

![Фрагмент локального результату](results/query-4-3.png)

**Пояснення:** Зіставлено всі області й усі доставки. Області без доставок залишаються, як і доставки без області.

**Складність:** Повне з’єднання регіонів і відфільтрованих замовлень плюс групування.

**Оптимізація:** При великому обсязі спочатку агрегувати доставки за ship_region_id, зберігаючи NULL-групу.

##### Завдання 4.4. Умовне з’єднання для доставлених замовлень

```sql
SELECT c.customer_id, c.contact_name, COUNT(o.order_id) AS delivered
FROM public.customers c
LEFT JOIN public.orders o
       ON o.customer_id = c.customer_id AND o.order_status = 'delivered'
GROUP BY c.customer_id, c.contact_name
ORDER BY delivered DESC, c.customer_id;
```

**Результат виконання:** 15 ряд.

![Фрагмент локального результату](results/query-4-4.png)

**Пояснення:** Статус у ON дозволяє підрахувати доставки, зберігаючи клієнтів без доставок.

**Складність:** Фільтр правого боку, зовнішнє з’єднання і групування.

**Оптимізація:** На великій вибірці порівняти з попереднім групуванням доставлених замовлень.

#### 5. Віконні функції

##### Завдання 5.1. Ранги цін усередині категорій

```sql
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
```

**Результат виконання:** 25 ряд.

![Фрагмент локального результату](results/query-5-1.png)

**Пояснення:** RANK пропускає позиції після рівних цін, DENSE_RANK зберігає послідовність, ROW_NUMBER додає стабільний розподіл за ID.

**Складність:** Сортування приблизно O(n log n) і лінійна обробка вікон.

**Оптимізація:** Для більшого каталогу перевірити складений індекс за категорією, ціною DESC і ID.

##### Завдання 5.2. Попереднє та наступне замовлення клієнта

```sql
SELECT o.customer_id, o.order_id, o.order_date,
       LAG(o.order_date) OVER chronology AS previous_date,
       LEAD(o.order_date) OVER chronology AS next_date,
       o.order_date - LAG(o.order_date) OVER chronology AS days_since_previous
FROM public.orders o
WHERE o.customer_id IS NOT NULL AND o.order_date IS NOT NULL
WINDOW chronology AS (PARTITION BY o.customer_id ORDER BY o.order_date, o.order_id)
ORDER BY o.customer_id, o.order_date, o.order_id;
```

**Результат виконання:** 31 ряд.

![Фрагмент локального результату](results/query-5-2.png)

**Пояснення:** LAG і LEAD порівнюють сусідні дати після розбиття на клієнтів. ID розв’язує нічиї.

**Складність:** Сортування замовлень у межах клієнтів і лінійна обробка вікна.

**Оптимізація:** За великого обсягу порівняти план з індексом за customer_id, order_date та order_id.

### Рівень 3

#### 6. Матеріалізоване представлення, рекурсія й процедура

##### Завдання 6.1. Матеріалізовані місячні продажі

```sql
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
```

```sql
SELECT sale_month, category_id, region_id, total_revenue, orders_count, avg_order_value
FROM lab02.mv_monthly_sales
ORDER BY sale_month, category_id, region_id NULLS LAST;
```

**Результат виконання:** 34 ряд.

![Фрагмент локального результату](results/query-6-1.png)

**Пояснення:** Збережено продажі за місяцем, категорією та регіоном доставки. Середнє дорівнює виручці групи, поділеній на кількість різних замовлень у групі.

**Складність:** Побудова потребує з’єднань та агрегації, а читання використовує вже підготовлені рядки.

**Оптимізація:** Оновлювати після нових даних. Індекси створено для дат і для зрізу категорія-місяць.

##### Завдання 6.2. Дерево підпорядкування через WITH RECURSIVE

```sql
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
```

**Результат виконання:** 8 ряд.

![Фрагмент локального результату](results/query-6-2.png)

**Пояснення:** Старт із працівників без керівника. Масив ID задає шлях і запобігає повтору вузла в гілці.

**Складність:** Робота залежить від кількості працівників і глибини дерева. Шляхи зберігають до d ID на рядок.

**Оптимізація:** Для пошуку підлеглих наявний індекс reports_to. Рекурсія охоплює гілки, досяжні від коренів.

##### Завдання 6.3. Параметризована процедура аналітики

```sql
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
```

```sql
CALL lab02.sales_for_month(DATE '2024-01-01', 1, NULL);
```

**Результат виконання:** 1 ряд.

![Скриншот із Supabase](results/supabase-procedure.png)

**Пояснення:** Процедура отримує місяць і необов’язкову категорію. INOUT повертає JSON із підсумком.

**Складність:** Фільтр поверх матеріалізованого представлення та агрегація обраного зрізу.

**Оптимізація:** Складений індекс підтримує пошук за категорією та місяцем.

## Аналіз продуктивності

### Дослідження планів виконання

Для кожного запиту виконано `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)` у локальному PostgreSQL. Наведено медіану `Execution Time` п’яти запусків після одного прогрівального. Для 6.3 виміряно внутрішню вибірку за місяцем і категорією, оскільки PostgreSQL не підтримує `EXPLAIN CALL`. Це малі навчальні дані, тому час залежить від середовища й кешу.

| Запит | Вузол верхнього рівня | Медіана, мс |
|---|---|---:|
| 1.1 | Sort | 0.401 |
| 1.2 | Sort | 0.324 |
| 1.3 | Sort | 0.596 |
| 2.1 | Sort | 0.250 |
| 2.2 | Sort | 0.290 |
| 2.3 | Sort | 0.102 |
| 3.1 | Sort | 0.274 |
| 3.2 | Sort | 0.080 |
| 3.3 | Sort | 0.553 |
| 3.4 | Nested Loop | 0.165 |
| 4.1 | Sort | 0.203 |
| 4.2 | Sort | 0.079 |
| 4.3 | Sort | 0.162 |
| 4.4 | Sort | 0.118 |
| 5.1 | Sort | 0.196 |
| 5.2 | WindowAgg | 0.108 |
| 6.1 | Sort | 0.039 |
| 6.2 | Sort | 0.125 |
| 6.3 | Aggregate | 0.046 |
| П.1 | Subquery Scan | 0.103 |
| П.2 | Sort | 0.273 |

**Найбільша виміряна медіана:** 1.3 — 0.596 мс.

**SQL для відтворення плану:**

```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT o.order_id, o.order_date, c.contact_name,
       e.last_name AS employee, p.product_name, i.quantity,
       ROUND(i.quantity * i.unit_price * (1 - COALESCE(i.discount, 0)), 2) AS net_amount
FROM public.orders o
JOIN public.customers c USING (customer_id)
JOIN public.employees e USING (employee_id)
JOIN public.order_items i USING (order_id)
JOIN public.products p USING (product_id)
ORDER BY o.order_date, o.order_id, i.order_item_id;
```

**Скорочене дерево фактичного плану:**

```text
Sort (rows=47, loops=1)
  Hash Join (rows=47, loops=1)
    Hash Join (rows=47, loops=1)
      Hash Join (rows=47, loops=1)
        Hash Join (rows=47, loops=1)
          Seq Scan on order_items (rows=47, loops=1)
          Hash (rows=31, loops=1)
            Seq Scan on orders (rows=31, loops=1)
        Hash (rows=15, loops=1)
          Seq Scan on customers (rows=15, loops=1)
      Hash (rows=8, loops=1)
        Seq Scan on employees (rows=8, loops=1)
    Hash (rows=25, loops=1)
      Seq Scan on products (rows=25, loops=1)
```

### Запропоновані оптимізації

1. Для запитів 3.1 і 3.3 один раз агрегувати дані за ключем замість повторних підпланів.
2. Для звітів за періодом застосовувати фільтр до `orders.order_date` і перевіряти використання наявного індексу за планом.
3. Для повторюваних зрізів читати вже агреговані групи з матеріалізованого представлення й оновлювати його після змін даних.

### Створені індекси

```sql
CREATE INDEX IF NOT EXISTS idx_lab02_month_region
    ON lab02.mv_monthly_sales (sale_month, region_id);
```

**Обґрунтування:** Пошук за місяцем і додатково за регіоном доставки.

```sql
CREATE INDEX IF NOT EXISTS idx_lab02_category_month
    ON lab02.mv_monthly_sales (category_id, sale_month);
```

**Обґрунтування:** Пошук за категорією та місяцем для аналітичної процедури.

На невеликому представленні PostgreSQL може вибрати послідовне сканування. Сам факт створення індексів не доводить прискорення.

## Порівняльний аналіз

### Топ-5 найдорожчих товарів у кожній категорії

##### Завдання П.1. Топ-5 товарів у категорії через вікно

```sql
WITH ranked AS (
    SELECT product_id, category_id, product_name, unit_price,
           ROW_NUMBER() OVER (PARTITION BY category_id ORDER BY unit_price DESC, product_id) AS pos
    FROM public.products WHERE category_id IS NOT NULL
)
SELECT product_id, category_id, product_name, unit_price
FROM ranked WHERE pos <= 5
ORDER BY category_id, unit_price DESC, product_id;
```

**Результат виконання:** 25 ряд.

![Фрагмент локального результату](results/query-P-1.png)

**Пояснення:** ROW_NUMBER дає п’ять позицій, а ID забезпечує стабільний порядок за однакових цін.

**Складність:** Сортування O(n log n) плюс проходження вікна.

**Оптимізація:** Складений індекс може дати відповідний порядок на великому каталозі.

##### Завдання П.2. Топ-5 товарів у категорії через підзапит

```sql
SELECT p.product_id, p.category_id, p.product_name, p.unit_price
FROM public.products p
WHERE p.category_id IS NOT NULL AND (
    SELECT COUNT(*) FROM public.products peer
    WHERE peer.category_id = p.category_id
      AND (peer.unit_price > p.unit_price OR
           (peer.unit_price = p.unit_price AND peer.product_id < p.product_id))
) < 5
ORDER BY p.category_id, p.unit_price DESC, p.product_id;
```

**Результат виконання:** 25 ряд.

![Фрагмент локального результату](results/query-P-2.png)

**Пояснення:** Товар потрапляє у вибірку, якщо його випереджають менш ніж п’ять товарів категорії.

**Складність:** Корельований підрахунок може повторно сканувати категорію для кожного товару.

**Оптимізація:** Для повного каталогу порівняти з одним віконним проходом.

Обидва способи повернули ті самі 25 рядків у однаковому порядку. Медіани становили 0.103 мс для віконного підходу та 0.273 мс для корельованого. Віконний підхід нумерує результат одного сортування. Корельований підхід перевіряє конкурентів для кожного товару, що може збільшити роботу на великому каталозі.

## Контрольні запитання

1. INNER JOIN включає рядки зі збігом ключів. LEFT JOIN зберігає всіх клієнтів, включно з тими, для кого замовлення відсутні.
2. WHERE відбирає окремі рядки до обчислення агрегатів. HAVING застосовується після групування, наприклад до груп із виручкою понад 50 000 грн.
3. Корельований підзапит використовує зовнішній рядок. У 3.1 середня ціна обчислюється для `p.category_id` поточного товару.
4. Вікна зберігають рядки окремих замовлень і дозволяють показати попередню або наступну дату. GROUP BY згортає записи до одного рядка на клієнта.
5. Матеріалізоване представлення зберігає обчислений результат і підтримує індекси. Нові продажі з’являються після REFRESH.
6. Для множинних JOIN слід фільтрувати за періодом, уникати зайвих стовпців, перевіряти індекси ключів з’єднань та зіставляти оцінені й фактичні рядки в EXPLAIN ANALYZE.
7. Для цін 1000, 800, 800, 600 RANK повертає 1, 2, 2, 4. DENSE_RANK повертає 1, 2, 2, 3.

## Висновки

**Самооцінка:** 5

**Обґрунтування:** реалізовано завдання всіх трьох рівнів, перевірено з’єднання, агрегати, підзапити, віконні функції, рекурсію та параметризовану процедуру. Для кожного запиту наведено результат, оцінку складності й можливу оптимізацію.
