CREATE OR REPLACE FUNCTION trg_check_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status_code = OLD.status_code THEN
        RETURN NEW;
    END IF;

    -- Разрешённые переходы статусов
    IF NOT (
        (OLD.status_code = 'new'         AND NEW.status_code IN ('assigned', 'rejected')) OR
        (OLD.status_code = 'assigned'    AND NEW.status_code IN ('in_progress', 'rejected')) OR
        (OLD.status_code = 'in_progress' AND NEW.status_code IN ('closed', 'rejected'))
    ) THEN
        RAISE EXCEPTION 'Переход % -> % запрещен', OLD.status_code, NEW.status_code
            USING ERRCODE = 'check_violation';
    END IF;

    -- Нельзя уйти в работу без назначенного сотрудника
    IF NEW.status_code = 'in_progress' AND NOT EXISTS (
        SELECT 1
        FROM request_assignments ra
        WHERE ra.request_id = NEW.request_id
    ) THEN
        RAISE EXCEPTION 'Нельзя перевести заявку % в работу без исполнителя', NEW.request_id
            USING ERRCODE = 'check_violation';
    END IF;

    -- Автопроставление даты закрытия
    IF NEW.status_code IN ('closed', 'rejected') AND NEW.closed_at IS NULL THEN
        NEW.closed_at := now()::TIMESTAMP;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS requests_status_check ON requests;

CREATE TRIGGER requests_status_check
BEFORE UPDATE OF status_code ON requests
FOR EACH ROW
EXECUTE FUNCTION trg_check_status();
