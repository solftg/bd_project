-- База данных: Система учета заявок ЖКХ
-- Файл: queries.sql
-- СУБД: PostgreSQL 14+

-- 1. 10 последних новых заявок (WHERE, ORDER BY, LIMIT)
SELECT
    r.request_id,
    r.resident_id,
    r.category_id,
    r.description,
    r.created_at,
    r.deadline_at
FROM requests r
WHERE r.status_code = 'new'
ORDER BY r.created_at DESC
LIMIT 10;

-- 2. Заявки с жильцом и адресом (INNER JOIN по 4 таблицам)
SELECT
    r.request_id,
    r.status_code,
    res.full_name AS resident_name,
    b.street,
    b.house_no,
    a.apt_no,
    c.name AS category_name,
    r.created_at
FROM requests r
INNER JOIN residents res  ON res.resident_id = r.resident_id
INNER JOIN apartments a   ON a.apartment_id = res.apartment_id
INNER JOIN buildings b    ON b.building_id = a.building_id
INNER JOIN categories c   ON c.category_id = r.category_id
ORDER BY r.request_id;

-- 3. Кто работает по открытым заявкам (INNER JOIN)
SELECT DISTINCT
    e.employee_id,
    e.full_name AS employee_name,
    d.name AS department_name,
    r.request_id,
    r.status_code,
    r.deadline_at
FROM request_assignments ra
INNER JOIN requests r     ON r.request_id = ra.request_id
INNER JOIN employees e    ON e.employee_id = ra.employee_id
INNER JOIN departments d  ON d.department_id = e.department_id
WHERE r.status_code NOT IN ('closed', 'rejected')
ORDER BY e.full_name, r.request_id;

-- 4. Жильцы без заявок (LEFT JOIN)
SELECT
    res.resident_id,
    res.full_name,
    res.phone,
    b.street,
    b.house_no,
    a.apt_no
FROM residents res
LEFT JOIN requests r    ON r.resident_id = res.resident_id
INNER JOIN apartments a ON a.apartment_id = res.apartment_id
INNER JOIN buildings b  ON b.building_id = a.building_id
WHERE r.request_id IS NULL
ORDER BY res.resident_id;

-- 5. Дома, где больше 8 заявок (GROUP BY, HAVING)
SELECT
    b.building_id,
    b.street,
    b.house_no,
    COUNT(r.request_id) AS requests_count
FROM buildings b
INNER JOIN apartments a ON a.building_id = b.building_id
INNER JOIN residents res  ON res.apartment_id = a.apartment_id
INNER JOIN requests r     ON r.resident_id = res.resident_id
GROUP BY b.building_id, b.street, b.house_no
HAVING COUNT(r.request_id) > 8
ORDER BY requests_count DESC, b.building_id;

-- 6. Средняя оценка мастеров с 3+ оценками (GROUP BY, HAVING)
SELECT
    e.employee_id,
    e.full_name,
    d.name AS department_name,
    COUNT(r.rating) AS ratings_count,
    ROUND(AVG(r.rating)::NUMERIC, 2) AS avg_rating
FROM employees e
INNER JOIN departments d          ON d.department_id = e.department_id
INNER JOIN request_assignments ra ON ra.employee_id = e.employee_id
INNER JOIN requests r             ON r.request_id = ra.request_id
WHERE r.rating IS NOT NULL
GROUP BY e.employee_id, e.full_name, d.name
HAVING COUNT(r.rating) >= 3
ORDER BY avg_rating DESC, ratings_count DESC;

-- 7. Заявки, выполнявшиеся дольше среднего (скалярный подзапрос)
SELECT
    r.request_id,
    c.name AS category_name,
    ROUND(EXTRACT(EPOCH FROM (r.closed_at - r.created_at)) / 3600, 1) AS hours_spent,
    (
        SELECT ROUND(AVG(EXTRACT(EPOCH FROM (r2.closed_at - r2.created_at)) / 3600)::NUMERIC, 1)
        FROM requests r2
        WHERE r2.closed_at IS NOT NULL
    ) AS avg_hours
FROM requests r
INNER JOIN categories c ON c.category_id = r.category_id
WHERE r.closed_at IS NOT NULL
  AND EXTRACT(EPOCH FROM (r.closed_at - r.created_at)) / 3600 > (
      SELECT AVG(EXTRACT(EPOCH FROM (r2.closed_at - r2.created_at)) / 3600)
      FROM requests r2
      WHERE r2.closed_at IS NOT NULL
  )
ORDER BY hours_spent DESC;

-- 8. Мастера с просроченными заявками (EXISTS)
SELECT
    e.employee_id,
    e.full_name,
    e.phone,
    d.name AS department_name
FROM employees e
INNER JOIN departments d ON d.department_id = e.department_id
WHERE EXISTS (
    SELECT 1
    FROM request_assignments ra
    INNER JOIN requests r ON r.request_id = ra.request_id
    WHERE ra.employee_id = e.employee_id
      AND (
          (r.closed_at IS NULL AND r.deadline_at < now())
          OR (r.closed_at IS NOT NULL AND r.closed_at > r.deadline_at)
      )
)
ORDER BY e.employee_id;

-- 9. Заявки сантехнической службы (IN)
SELECT
    r.request_id,
    r.status_code,
    r.category_id,
    r.created_at,
    r.description
FROM requests r
WHERE r.category_id IN (
    SELECT c.category_id
    FROM categories c
    INNER JOIN departments d ON d.department_id = c.department_id
    WHERE d.name = 'Сантехническая служба'
)
ORDER BY r.created_at DESC;

-- 10. Заявки по месяцам и изменение к предыдущему месяцу (CTE, LAG)
WITH monthly_stats AS (
    SELECT
        date_trunc('month', created_at)::DATE AS month_start,
        COUNT(*) AS requests_count
    FROM requests
    GROUP BY date_trunc('month', created_at)
)
SELECT
    month_start,
    requests_count,
    LAG(requests_count) OVER (ORDER BY month_start) AS prev_month_count,
    requests_count - LAG(requests_count) OVER (ORDER BY month_start) AS diff_from_prev
FROM monthly_stats
ORDER BY month_start;

-- 11. Рейтинг мастеров внутри службы по числу закрытых заявок (RANK() OVER)
WITH emp_closed AS (
    SELECT
        e.employee_id,
        e.full_name,
        e.department_id,
        d.name AS department_name,
        COUNT(r.request_id) AS closed_count
    FROM employees e
    INNER JOIN departments d          ON d.department_id = e.department_id
    LEFT JOIN request_assignments ra  ON ra.employee_id = e.employee_id
    LEFT JOIN requests r              ON r.request_id = ra.request_id AND r.status_code = 'closed'
    GROUP BY e.employee_id, e.full_name, e.department_id, d.name
)
SELECT
    department_name,
    full_name,
    closed_count,
    RANK() OVER (PARTITION BY department_id ORDER BY closed_count DESC) AS rank_in_dept
FROM emp_closed
ORDER BY department_name, rank_in_dept, full_name;

-- 12. Жильцы с заявками, но без оценок (EXCEPT)
SELECT resident_id
FROM requests
EXCEPT
SELECT resident_id
FROM requests
WHERE rating IS NOT NULL
ORDER BY resident_id;

-- 13. Степень просрочки (CASE, работа с датами)
SELECT
    r.request_id,
    r.status_code,
    r.created_at,
    r.deadline_at,
    r.closed_at,
    ROUND(
        (EXTRACT(EPOCH FROM (COALESCE(r.closed_at, now()::TIMESTAMP) - r.deadline_at)) / 3600)::NUMERIC,
        1
    ) AS delay_hours,
    CASE
        WHEN COALESCE(r.closed_at, now()::TIMESTAMP) <= r.deadline_at THEN 'В срок'
        WHEN EXTRACT(EPOCH FROM (COALESCE(r.closed_at, now()::TIMESTAMP) - r.deadline_at)) / 3600 <= 12 THEN 'Незначительная просрочка'
        WHEN EXTRACT(EPOCH FROM (COALESCE(r.closed_at, now()::TIMESTAMP) - r.deadline_at)) / 3600 <= 48 THEN 'Средняя просрочка'
        ELSE 'Критическая просрочка'
    END AS delay_level
FROM requests r
ORDER BY delay_hours DESC;

-- 14. Адрес одной строкой и инициалы жильца (функции строк)
SELECT
    res.resident_id,
    SPLIT_PART(res.full_name, ' ', 1) || ' ' ||
    LEFT(SPLIT_PART(res.full_name, ' ', 2), 1) || '.' ||
    CASE
        WHEN SPLIT_PART(res.full_name, ' ', 3) <> ''
            THEN LEFT(SPLIT_PART(res.full_name, ' ', 3), 1) || '.'
        ELSE ''
    END AS initials,
    CONCAT_WS(', ', b.street, 'д. ' || b.house_no, 'кв. ' || a.apt_no) AS full_address,
    COALESCE(res.email, 'не указан') AS email_info
FROM residents res
INNER JOIN apartments a ON a.apartment_id = res.apartment_id
INNER JOIN buildings b  ON b.building_id = a.building_id
ORDER BY res.resident_id;

-- 15. Представление просроченных заявок (CREATE VIEW)
CREATE OR REPLACE VIEW v_overdue_requests AS
SELECT
    r.request_id,
    r.status_code,
    res.full_name AS resident_name,
    CONCAT_WS(', ', b.street, 'д. ' || b.house_no, 'кв. ' || a.apt_no) AS address,
    c.name AS category_name,
    d.name AS department_name,
    r.created_at,
    r.deadline_at,
    r.closed_at,
    ROUND(
        (EXTRACT(EPOCH FROM (COALESCE(r.closed_at, now()::TIMESTAMP) - r.deadline_at)) / 3600)::NUMERIC,
        1
    ) AS overdue_hours
FROM requests r
INNER JOIN residents res  ON res.resident_id = r.resident_id
INNER JOIN apartments a   ON a.apartment_id = res.apartment_id
INNER JOIN buildings b    ON b.building_id = a.building_id
INNER JOIN categories c   ON c.category_id = r.category_id
INNER JOIN departments d  ON d.department_id = c.department_id
WHERE (r.closed_at IS NULL AND r.deadline_at < now())
   OR (r.closed_at IS NOT NULL AND r.closed_at > r.deadline_at);
