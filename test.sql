BEGIN;

DO $$
DECLARE
    v_req_explicit_dt INTEGER;
    v_created         TIMESTAMP := TIMESTAMP '2026-06-01 08:00:00';
    v_row             requests%ROWTYPE;
BEGIN
    INSERT INTO requests (resident_id, category_id, status_code, description, created_at, deadline_at)
    VALUES (
        104, 1, 'new', 'Проверка явного closed_at',
        v_created,
        v_created + INTERVAL '4 hours'
    )
    RETURNING request_id INTO v_req_explicit_dt;

    UPDATE requests
    SET status_code = 'rejected',
        closed_at   = v_created + INTERVAL '2 hours'
    WHERE request_id = v_req_explicit_dt
    RETURNING * INTO v_row;

    IF v_row.closed_at <> v_created + INTERVAL '2 hours' THEN
        RAISE EXCEPTION 'FAIL: closed_at перезаписан: %', v_row.closed_at;
    END IF;

    RAISE NOTICE 'OK: explicit closed_at preserved (%s)', v_row.closed_at;
END;
$$;

ROLLBACK;
