-- Optional demo data so every page has something to show.
-- Run AFTER create_staff.py (it needs a user) and after the tasks table exists.
INSERT INTO disasters (reported_by, disaster_name, disaster_type, location, severity, status)
VALUES ((SELECT MIN(user_id) FROM users), 'Coastal Flood 2026', 'Flood', 'Famagusta', 'High', 'Active');

INSERT INTO response_teams (disaster_id, team_name, team_type, leader, status)
VALUES ((SELECT MIN(disaster_id) FROM disasters), 'Alpha Rescue', 'Search and rescue', 'Elif Demir', 'Deployed'),
       (NULL, 'Bravo Medical', 'Medical', 'Dr. Ahmet Kaya', 'Available');

INSERT INTO team_members (team_id, full_name, role)
VALUES ((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Rescue'), 'Elif Demir', 'Team lead'),
       ((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Rescue'), 'Can Yilmaz', 'Diver'),
       ((SELECT team_id FROM response_teams WHERE team_name = 'Bravo Medical'), 'Dr. Ahmet Kaya', 'Doctor');

INSERT INTO tasks (team_id, assigned_to, created_by, title, status)
VALUES ((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Rescue'),
        (SELECT member_id FROM team_members WHERE full_name = 'Can Yilmaz'),
        (SELECT MIN(user_id) FROM users), 'Search the flooded east district', 'In progress');

INSERT INTO shelters (disaster_id, shelter_name, location, capacity, current_occupancy)
VALUES ((SELECT MIN(disaster_id) FROM disasters), 'City Sports Hall', 'Famagusta centre', 200, 120);

INSERT INTO victims (disaster_id, registered_by, full_name, age, injury_status, assistance_status)
VALUES ((SELECT MIN(disaster_id) FROM disasters), (SELECT MIN(user_id) FROM users), 'Maria Ioannou', 34, 'None', 'Not assisted');

INSERT INTO resources (resource_name, category, quantity_available, unit)
VALUES ('Bottled water', 'Food and water', 500, 'bottles'),
       ('Blankets', 'Shelter', 150, 'pieces');
