-- Run this ONCE on your existing Neon database (it only adds the new tasks table).
BEGIN;

CREATE TABLE tasks (
    task_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    team_id      INT NOT NULL REFERENCES response_teams(team_id),
    assigned_to  INT REFERENCES team_members(member_id) ON DELETE SET NULL,
    created_by   INT NOT NULL REFERENCES users(user_id),
    title        VARCHAR(150) NOT NULL,
    description  TEXT,
    status       VARCHAR(20) NOT NULL DEFAULT 'Pending'
                 CHECK (status IN ('Pending', 'In progress', 'Done')),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_tasks_team ON tasks(team_id);

COMMIT;
