-- База данных: Система учета заявок ЖКХ
-- Файл: data.sql
-- СУБД: PostgreSQL 14+
-- Важно: запускать после schema.sql и ДО triggers.sql

BEGIN;

-- 1. STATUSES (6 строк)
INSERT INTO statuses (status_code, name) VALUES
    ('new',         'Новая'),
    ('assigned',    'Назначена'),
    ('in_progress', 'В работе'),
    ('done',        'Выполнена'),
    ('closed',      'Закрыта'),
    ('rejected',    'Отклонена');

-- 2. DEPARTMENTS (5 строк)
INSERT INTO departments (department_id, name) VALUES
    (1, 'Сантехническая служба'),
    (2, 'Электромонтажная служба'),
    (3, 'Служба отопления и вентиляции'),
    (4, 'Общестроительная служба'),
    (5, 'Аварийно-диспетчерская служба');

-- 3. CATEGORIES (12 строк)
INSERT INTO categories (category_id, department_id, name, norm_hours) VALUES
    (1,  1, 'Протечка трубы',                 4.00),
    (2,  1, 'Засор канализации',              6.00),
    (3,  1, 'Неисправность смесителя',       24.00),
    (4,  2, 'Нет электричества в квартире',   4.00),
    (5,  2, 'Неисправность розетки',         24.00),
    (6,  2, 'Перегорел свет в подъезде',     12.00),
    (7,  3, 'Холодные батареи',              12.00),
    (8,  3, 'Шум или засор вентиляции',      48.00),
    (9,  4, 'Поломка входной двери',         24.00),
    (10, 4, 'Трещина или дефект стены',      72.00),
    (11, 5, 'Аварийный прорыв стояка',        2.00),
    (12, 5, 'Короткое замыкание в щитке',     2.00);

-- 4. BUILDINGS (30 строк)
INSERT INTO buildings (building_id, street, house_no)
SELECT
    g AS building_id,
    (ARRAY[
        'ул. Ленина', 'ул. Мира', 'ул. Советская', 'пр. Победы',
        'ул. Гагарина', 'ул. Пушкина', 'ул. Садовая', 'ул. Кирова',
        'ул. Молодежная', 'ул. Парковая'
    ])[((g - 1) % 10) + 1] AS street,
    ((g - 1) / 10 * 10 + ((g - 1) % 10) + 1)::TEXT AS house_no
FROM generate_series(1, 30) AS g;

-- 5. APARTMENTS (100 строк)
INSERT INTO apartments (apartment_id, building_id, apt_no, area)
SELECT
    g AS apartment_id,
    ((g - 1) % 30) + 1 AS building_id,
    (((g - 1) / 30) * 10 + ((g - 1) % 10) + 1)::TEXT AS apt_no,
    ROUND((32 + ((g * 7) % 68) + ((g % 4) * 0.5))::NUMERIC, 2) AS area
FROM generate_series(1, 100) AS g;

-- 6. EMPLOYEES (30 строк: по 6 в каждой службе; часть неактивна)
INSERT INTO employees (employee_id, department_id, full_name, phone, is_active)
SELECT
    g AS employee_id,
    ((g - 1) % 5) + 1 AS department_id,
    (ARRAY[
        'Иванов', 'Петров', 'Сидоров', 'Смирнов', 'Кузнецов',
        'Попов', 'Васильев', 'Соколов', 'Михайлов', 'Новиков',
        'Федоров', 'Морозов', 'Волков', 'Алексеев', 'Лебедев'
    ])[((g - 1) % 15) + 1] || ' ' ||
    (ARRAY['Алексей', 'Дмитрий', 'Сергей', 'Андрей', 'Максим', 'Илья', 'Николай'])[((g - 1) % 7) + 1] || ' ' ||
    (ARRAY['Сергеевич', 'Иванович', 'Петрович', 'Александрович', 'Викторович'])[((g - 1) % 5) + 1] AS full_name,
    '+7901' || LPAD(g::TEXT, 7, '0') AS phone,
    (g <= 27) AS is_active -- 28..30 уволены/неактивны
FROM generate_series(1, 30) AS g;

-- 7. RESIDENTS (130 строк; у части нет email)
INSERT INTO residents (resident_id, apartment_id, full_name, phone, email)
SELECT
    g AS resident_id,
    ((g - 1) % 100) + 1 AS apartment_id,
    (ARRAY[
        'Орлова', 'Андреев', 'Макарова', 'Никитин', 'Захарова',
        'Зайцев', 'Соловьева', 'Борисов', 'Яковлева', 'Григорьев',
        'Романова', 'Воробьев', 'Сергеева', 'Козлов', 'Павлова'
    ])[((g - 1) % 15) + 1] || ' ' ||
    (ARRAY['Анна', 'Олег', 'Елена', 'Игорь', 'Мария', 'Павел', 'Ольга', 'Виктор'])[((g - 1) % 8) + 1] || ' ' ||
    (ARRAY['Ивановна', 'Петрович', 'Сергеевна', 'Николаевич', 'Алексеевна'])[((g - 1) % 5) + 1] AS full_name,
    '+7916' || LPAD(g::TEXT, 7, '0') AS phone,
    CASE WHEN g % 4 = 0 THEN NULL ELSE 'resident' || g || '@example.ru' END AS email
FROM generate_series(1, 130) AS g;

-- 8. REQUESTS (220 строк)
-- Жильцы 101..130 остаются без заявок (для запроса LEFT JOIN).
-- Открытых заявок: 40 (g от 181 до 220), у каждого жильца и категории они уникальны (ux_open_request).
INSERT INTO requests (
    request_id, resident_id, category_id, status_code,
    description, created_at, deadline_at, closed_at, rating
)
SELECT
    g AS request_id,
    ((g - 1) % 100) + 1 AS resident_id,
    ((g - 1) % 12) + 1 AS category_id,
    CASE
        WHEN g <= 155 THEN 'closed'
        WHEN g <= 180 THEN 'rejected'
        WHEN g <= 190 THEN 'new'
        WHEN g <= 200 THEN 'assigned'
        WHEN g <= 210 THEN 'in_progress'
        ELSE 'done'
    END AS status_code,
    'Обращение №' || g || ': ' || (ARRAY[
        'требуется осмотр и ремонт на месте',
        'обнаружена неисправность, нужна помощь мастера',
        'проблема повторяется со вчерашнего дня',
        'необходима срочная проверка оборудования'
    ])[((g - 1) % 4) + 1] AS description,
    -- Распределение даты создания по последним 6 месяцам
    ts.created_at,
    -- Срок = создание + норматив категории
    ts.created_at + (c.norm_hours || ' hours')::INTERVAL AS deadline_at,
    -- closed_at только для closed и rejected; часть просрочена
    CASE
        WHEN g <= 180 THEN
            ts.created_at + (
                CASE
                    WHEN g % 5 = 0 THEN c.norm_hours + 10 + (g % 24) -- просрочено
                    ELSE GREATEST(1, c.norm_hours - (g % 4))          -- в срок
                END || ' hours'
            )::INTERVAL
        ELSE NULL
    END AS closed_at,
    -- Оценка только у части закрытых заявок (чтобы были и без оценок)
    CASE
        WHEN g <= 155 AND g % 3 <> 0 THEN (3 + (g % 3))::SMALLINT
        ELSE NULL
    END AS rating
FROM generate_series(1, 220) AS g
JOIN categories c ON c.category_id = ((g - 1) % 12) + 1
CROSS JOIN LATERAL (
    SELECT (now()::TIMESTAMP - (((225 - g) * 18) || ' hours')::INTERVAL) AS created_at
) ts;

-- 9. REQUEST_ASSIGNMENTS (230 строк)
-- Назначение мастеров из нужной службы; мастера 26..30 остаются без назначений.
INSERT INTO request_assignments (request_id, employee_id, assigned_at)
SELECT
    r.request_id,
    -- Выбираем активного сотрудника соответствующей службы (id 1..25)
    c.department_id + (((r.request_id - 1) % 5) * 5) AS employee_id,
    r.created_at + INTERVAL '30 minutes' AS assigned_at
FROM requests r
JOIN categories c ON c.category_id = r.category_id
WHERE r.status_code IN ('assigned', 'in_progress', 'done', 'closed', 'rejected')
ORDER BY r.request_id
LIMIT 210;

-- еще 20 вторых назначений на закрытые заявки, чтобы всего было 230 строк
INSERT INTO request_assignments (request_id, employee_id, assigned_at)
SELECT
    r.request_id,
    c.department_id + ((((r.request_id) % 5) * 5)) AS employee_id,
    r.created_at + INTERVAL '2 hours' AS assigned_at
FROM requests r
JOIN categories c ON c.category_id = r.category_id
WHERE r.request_id <= 20;

-- 10. REQUEST_HISTORY (220 строк: по одной записи текущего статуса на каждую заявку)
INSERT INTO request_history (request_id, old_status, new_status, changed_at, changed_by)
SELECT
    r.request_id,
    CASE WHEN r.status_code = 'new' THEN NULL ELSE 'new' END AS old_status,
    r.status_code AS new_status,
    COALESCE(r.closed_at, r.created_at + INTERVAL '1 hour') AS changed_at,
    CASE WHEN r.status_code = 'new' THEN NULL ELSE ((r.request_id - 1) % 25) + 1 END AS changed_by
FROM requests r;


SELECT setval(pg_get_serial_sequence('departments', 'department_id'), (SELECT MAX(department_id) FROM departments));
SELECT setval(pg_get_serial_sequence('buildings', 'building_id'),     (SELECT MAX(building_id) FROM buildings));
SELECT setval(pg_get_serial_sequence('apartments', 'apartment_id'),   (SELECT MAX(apartment_id) FROM apartments));
SELECT setval(pg_get_serial_sequence('employees', 'employee_id'),     (SELECT MAX(employee_id) FROM employees));
SELECT setval(pg_get_serial_sequence('categories', 'category_id'),    (SELECT MAX(category_id) FROM categories));
SELECT setval(pg_get_serial_sequence('residents', 'resident_id'),     (SELECT MAX(resident_id) FROM residents));
SELECT setval(pg_get_serial_sequence('requests', 'request_id'),       (SELECT MAX(request_id) FROM requests));
SELECT setval(pg_get_serial_sequence('request_history', 'history_id'),(SELECT MAX(history_id) FROM request_history));

COMMIT;
