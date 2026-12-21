/*INSERT INTO Location (city, region) VALUES
('Nicosia',   'Central'),
('Famagusta', 'East'),
('Kyrenia',   'North'),
('Limassol',  'South');

INSERT INTO Disaster (type, severity, start_date, location_id) VALUES
('Flood',      3, '2026-11-02', 2),
('Earthquake', 5, '2026-11-20', 1),
('Wildfire',   4, '2026-12-01', 3);

INSERT INTO Shelter (name, capacity, location_id) VALUES
('City Hall Shelter',   100, 1),
('Sports Hall Shelter',  60, 2),
('School Shelter',       40, 3);

INSERT INTO Victim (name, age, status, disaster_id, shelter_id) VALUES
('Ali Hassan',  34, 'Safe',    1, 2),
('Sara Ahmed',  27, 'Injured', 2, 1),
('Omar Khalid', 45, 'Rescued', 2, 1),
('Lina Yusuf',   8, 'Safe',    3, 3),
('Mona Saeed',  61, 'Missing', 3, NULL),
('Ziad Karim',  19, 'Injured', 1, 2);

INSERT INTO RescueTeam (team_name, specialization, members_count) VALUES
('Alpha Team',   'Search and Rescue', 12),
('Bravo Team',   'Medical',            8),
('Charlie Team', 'Firefighting',      15);

INSERT INTO TeamAssignment (team_id, disaster_id, assigned_date) VALUES
(1, 2, '2026-11-20'),
(2, 2, '2026-11-21'),
(3, 3, '2026-12-01'),
(1, 1, '2026-11-02');

INSERT INTO Resource (name, quantity, disaster_id) VALUES
('Water Bottles', 5000, 1),
('Medicine Kits',  300, 2),
('Tents',          150, 2),
('Food Packs',    2000, 3);

-- Example UPDATEs
UPDATE Victim   SET status = 'Rescued', shelter_id = 3 WHERE name = 'Mona Saeed';
UPDATE Resource SET quantity = quantity - 50 WHERE name = 'Tents';
