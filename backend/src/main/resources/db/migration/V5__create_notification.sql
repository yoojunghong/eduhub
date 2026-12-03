CREATE TABLE notification (
    id            BIGSERIAL PRIMARY KEY,
    employee_id   BIGINT       NOT NULL,
    enrollment_id BIGINT       NOT NULL,
    type          VARCHAR(30)  NOT NULL,
    message       VARCHAR(200) NOT NULL,
    created_at    TIMESTAMPTZ  NOT NULL
);
-- FR-09: 한 신청에 같은 종류 알림은 1건
CREATE UNIQUE INDEX ux_notification_enrollment_type ON notification (enrollment_id, type);
-- 나중에 "내 알림" 조회용
CREATE INDEX idx_notification_employee ON notification (employee_id, id DESC);
