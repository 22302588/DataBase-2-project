-- Optional demo data so the pages are not empty. Run AFTER create_staff.py.
INSERT INTO disasters (reported_by, disaster_name, disaster_type, location, severity, status)
VALUES ((SELECT MIN(user_id) FROM users), 'Coastal Flood 2026', 'Flood', 'Famagusta', 'High', 'Active');

INSERT INTO response_teams (disaster_id, team_name, team_type, leader, status)
VALUES ((SELECT MIN(disaster_id) FROM disasters), 'Alpha Rescue', 'Search and rescue', 'Elif Demir', 'Deployed'),
       (NULL, 'Bravo Medical', 'Medical', 'Dr. Ahmet Kaya', 'Available');

INSERT INTO team_members (team_id, full_name, role)
VALUES ((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Rescue'), 'Elif Demir', 'Team lead'),
       ((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Rescue'), 'Can Yilmaz', 'Diver'),
       ((SELECT team_id FROM response_teams WHERE team_name = 'Bravo Medical'), 'Dr. Ahmet Kaya', 'Doctor');
