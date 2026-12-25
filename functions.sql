-- База данных: Система учета заявок ЖКХ
-- Файл: functions.sql
-- СУБД: PostgreSQL 14+

BEGIN;

-- 1. Скалярная функция: длительность заявки в часах
CREATE OR REPLACE FUNCTION fn_request_duration(p_request_id INTEGER)
RETURNS NUMERIC
LANGUAGE sql
STABLE
AS $$ SELECT ROUND( (EXTRACT(EPOCH FROM (COALESCE(closed_at, now()::TIMESTAMP) - created_at)) / 3600)::NUMERIC, 1 ) 
FROM requests 
WHERE request_id = p_request_id; 
$$;

-- 2. Табличная функция: отчет по мастерам за период
CREATE OR REPLACE FUNCTION fn_employee_report(
    p_date_from TIMESTAMP,
    p_date_to   TIMESTAMP
)
RETURNS TABLE (
    employee_id     INTEGER,
    full_name       VARCHAR(150),
    department_name VARCHAR(100),
    assigned_count  BIGINT,
    closed_count    BIGINT,
    avg_rating      NUMERIC(4, 2)
)
LANGUAGE sql
STABLE
AS $$ SELECT e.employee_id, e.full_name, d.name AS department_name, C
OUNT(ra.request_id) AS assigned_count, 
COUNT(r.request_id) FILTER (WHERE r.status_code = 'closed') AS closed_count, 
ROUND(AVG(r.rating)::NUMERIC, 2) AS avg_rating 
FROM employees e 
INNER JOIN departments d ON d.department_id = e.department_id 
LEFT JOIN request_assignments ra ON ra.employee_id = e.employee_id 
	AND ra.assigned_at >= p_date_from AND ra.assigned_at <= p_date_to 
LEFT JOIN requests r ON r.request_id = ra.request_id 
GROUP BY e.employee_id, e.full_name, d.name 
ORDER BY closed_count DESC, assigned_count DESC, e.employee_id; $$;

-- 3. Функция бизнес-операции: создание заявки с проверками
CREATE OR REPLACE FUNCTION fn_create_request(
    p_resident_id  INTEGER,
    p_category_id  INTEGER,
    p_description  TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$ DECLARE v_norm_hours NUMERIC(6, 2); 
v_created_at TIMESTAMP := now()::TIMESTAMP; 
v_request_id INTEGER; 
BEGIN 
IF NOT EXISTS (SELECT 1 FROM residents WHERE resident_id = p_resident_id) 
	THEN RAISE EXCEPTION 'Жилец с ID \% не найден', p_resident_id USING ERRCODE = 'foreign_key_violation'; 
END IF;      
SELECT norm_hours INTO v_norm_hours 
FROM categories 
WHERE category_id = p_category_id;      
IF v_norm_hours IS NULL 
	THEN RAISE EXCEPTION 'Категория с ID \% не найдена', p_category_id 
	USING ERRCODE = 'foreign_key_violation'; END IF;     
IF p_description IS NULL OR length(btrim(p_description)) < 10 
	THEN RAISE EXCEPTION 'Описание заявки должно содержать минимум 10 символов' USING ERRCODE = 'check_violation'; 
END IF;      
IF EXISTS ( SELECT 1 FROM requests WHERE resident_id = p_resident_id 
						AND category_id = p_category_id AND closed_at IS NULL ) 
	THEN RAISE EXCEPTION 'У жильца \% уже есть открытая заявка по категории \%', p_resident_id, p_category_id 
		USING ERRCODE = 'unique_violation'; 
END IF;      
INSERT INTO 
	requests ( resident_id, category_id, status_code, description, created_at, deadline_at, closed_at, rating ) 
				VALUES ( p_resident_id, p_category_id, 'new', btrim(p_description), 
				v_created_at, v_created_at + (v_norm_hours \vert{}\vert{} ' hours')::INTERVAL, NULL, NULL ) 
	RETURNING request_id INTO v_request_id;      
	RETURN v_request_id; 
END; 
$$;

COMMIT;
