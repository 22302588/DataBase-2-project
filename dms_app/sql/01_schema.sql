-- Disaster Management System schema (PostgreSQL / Neon)
-- Parent tables come first, so every REFERENCES target already exists.
--BEGIN;

CREATE TABLE user_groups (
    group_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    group_name   VARCHAR(50) NOT NULL UNIQUE,
    description  TEXT
);

CREATE TABLE users (
    user_id        INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    group_id       INT NOT NULL REFERENCES user_groups(group_id),
    username       VARCHAR(50) NOT NULL UNIQUE,
    password_hash  VARCHAR(255) NOT NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE disasters (
    disaster_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    reported_by    INT NOT NULL REFERENCES users(user_id),
    disaster_name  VARCHAR(100) NOT NULL,
    disaster_type  VARCHAR(50) NOT NULL,
    location       VARCHAR(150) NOT NULL,
    severity       VARCHAR(20) NOT NULL,
    status         VARCHAR(20) NOT NULL,
    date_reported  TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE response_teams (
    team_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    disaster_id  INT REFERENCES disasters(disaster_id),
    team_name    VARCHAR(100) NOT NULL,
    team_type    VARCHAR(50) NOT NULL,
    leader       VARCHAR(100),
    contact      VARCHAR(50),
    status       VARCHAR(20) NOT NULL
);

CREATE TABLE team_members (
    member_id  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    team_id    INT NOT NULL REFERENCES response_teams(team_id),
    user_id    INT UNIQUE REFERENCES users(user_id),
    full_name  VARCHAR(100) NOT NULL,
    role       VARCHAR(50),
    contact    VARCHAR(50)
);

CREATE TABLE shelters (
    shelter_id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    disaster_id        INT NOT NULL REFERENCES disasters(disaster_id),
    shelter_name       VARCHAR(100) NOT NULL,
    location           VARCHAR(150) NOT NULL,
    capacity           INT NOT NULL CHECK (capacity >= 0),
    current_occupancy  INT NOT NULL DEFAULT 0,
    CHECK (current_occupancy BETWEEN 0 AND capacity)
);

CREATE TABLE victims (
    victim_id          INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    disaster_id        INT NOT NULL REFERENCES disasters(disaster_id),
    registered_by      INT NOT NULL REFERENCES users(user_id),
    full_name          VARCHAR(100) NOT NULL,
    age                INT CHECK (age BETWEEN 0 AND 130),
    contact            VARCHAR(50),
    injury_status      VARCHAR(30),
    assistance_status  VARCHAR(30)
);

CREATE TABLE resources (
    resource_id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    resource_name       VARCHAR(100) NOT NULL,
    category            VARCHAR(50),
    quantity_available  INT NOT NULL DEFAULT 0 CHECK (quantity_available >= 0),
    unit                VARCHAR(20) NOT NULL
);

CREATE TABLE relief_distributions (
    distribution_id    INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    victim_id          INT NOT NULL REFERENCES victims(victim_id),
    shelter_id         INT REFERENCES shelters(shelter_id),
    recorded_by        INT NOT NULL REFERENCES users(user_id),
    distribution_date  TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE distribution_items (
    distribution_item_id  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    distribution_id       INT NOT NULL REFERENCES relief_distributions(distribution_id),
    resource_id           INT NOT NULL REFERENCES resources(resource_id),
    quantity              INT NOT NULL CHECK (quantity > 0),
    UNIQUE (distribution_id, resource_id)
);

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

--COMMIT;
