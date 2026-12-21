-- =====================================================================
-- 06  SAMPLE DATA
-- Ported from the team's insert.sql (written for an earlier schema).
-- Needs at least one user (run create_staff.py first) and the objects from 03 and 04.
-- Run ONCE on an empty database; it stops if the sample data is already there.
--
-- How the old data was mapped to the current tables:
--   Location(city, region)      -> text in disasters.location / shelters.location
--   Disaster.severity 3 / 4 / 5 -> Medium / High / Critical
--   Victim.status               -> injury_status + assistance_status
--        Safe -> None, Assisted | Injured -> Serious, In progress
--        Rescued -> None, Assisted | Missing -> None, Not assisted
--   Victim.shelter_id           -> shelters.current_occupancy (set with admit_to_shelter)
--   TeamAssignment              -> response_teams.disaster_id (one disaster per team;
--                                  Alpha Team's second assignment, to the flood, is not kept)
--   RescueTeam.members_count    -> not stored; a few sample team_members are added instead
--   Resource.disaster_id        -> not stored; resources are a shared stock now
--   Added (not in the old file): sample team members, two sample tasks, and relief
--   distributions recorded with distribute_relief.
-- =====================================================================

BEGIN;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users) THEN
        RAISE EXCEPTION 'Create a staff user first: py create_staff.py yourname';
    END IF;
    IF EXISTS (SELECT 1 FROM disasters WHERE disaster_name = 'Famagusta Flood') THEN
        RAISE EXCEPTION 'Sample data is already loaded';
    END IF;
END $$;

INSERT INTO disasters (reported_by, disaster_name, disaster_type, location, severity, status, date_reported) VALUES
((SELECT MIN(user_id) FROM users), 'Famagusta Flood',    'Flood',      'Famagusta, East',  'Medium',   'Contained', '2026-11-02'),
((SELECT MIN(user_id) FROM users), 'Nicosia Earthquake', 'Earthquake', 'Nicosia, Central', 'Critical', 'Active',    '2026-11-20'),
((SELECT MIN(user_id) FROM users), 'Kyrenia Wildfire',   'Wildfire',   'Kyrenia, North',   'High',     'Active',    '2026-12-01');

INSERT INTO shelters (disaster_id, shelter_name, location, capacity, current_occupancy) VALUES
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Nicosia Earthquake'), 'City Hall Shelter',   'Nicosia, Central', 100, 0),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Famagusta Flood'),    'Sports Hall Shelter', 'Famagusta, East',   60, 0),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Kyrenia Wildfire'),   'School Shelter',      'Kyrenia, North',    40, 0);

INSERT INTO victims (disaster_id, registered_by, full_name, age, injury_status, assistance_status) VALUES
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Famagusta Flood'),    (SELECT MIN(user_id) FROM users), 'Ali Hassan',  34, 'None',    'Assisted'),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Nicosia Earthquake'), (SELECT MIN(user_id) FROM users), 'Sara Ahmed',  27, 'Serious', 'In progress'),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Nicosia Earthquake'), (SELECT MIN(user_id) FROM users), 'Omar Khalid', 45, 'None',    'Assisted'),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Kyrenia Wildfire'),   (SELECT MIN(user_id) FROM users), 'Lina Yusuf',   8, 'None',    'Assisted'),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Kyrenia Wildfire'),   (SELECT MIN(user_id) FROM users), 'Mona Saeed',  61, 'None',    'Not assisted'),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Famagusta Flood'),    (SELECT MIN(user_id) FROM users), 'Ziad Karim',  19, 'Serious', 'In progress');

-- who is staying in which shelter (the old Victim.shelter_id), through the procedure
-- (CALL does not accept subqueries as arguments, so ids are read into variables first)
DO $$
DECLARE
    sh_city   INT := (SELECT shelter_id FROM shelters WHERE shelter_name = 'City Hall Shelter');
    sh_sports INT := (SELECT shelter_id FROM shelters WHERE shelter_name = 'Sports Hall Shelter');
    sh_school INT := (SELECT shelter_id FROM shelters WHERE shelter_name = 'School Shelter');
    v_free INT;
BEGIN
    CALL admit_to_shelter(sh_city,   2, v_free);  -- Sara, Omar
    CALL admit_to_shelter(sh_sports, 2, v_free);  -- Ali, Ziad
    CALL admit_to_shelter(sh_school, 1, v_free);  -- Lina
END $$;

INSERT INTO response_teams (disaster_id, team_name, team_type, status) VALUES
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Nicosia Earthquake'), 'Alpha Team',   'Search and Rescue', 'Deployed'),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Nicosia Earthquake'), 'Bravo Team',   'Medical',           'Deployed'),
((SELECT disaster_id FROM disasters WHERE disaster_name = 'Kyrenia Wildfire'),   'Charlie Team', 'Firefighting',      'Deployed');

-- sample members (the old file only had a head count)
INSERT INTO team_members (team_id, full_name, role) VALUES
((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Team'),   'Nikos Georgiou',  'Team lead'),
((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Team'),   'Elena Ioannou',   'Rescue specialist'),
((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Team'),   'Mehmet Aydin',    'Driver'),
((SELECT team_id FROM response_teams WHERE team_name = 'Bravo Team'),   'Dr. Maria Pavlou', 'Doctor'),
((SELECT team_id FROM response_teams WHERE team_name = 'Bravo Team'),   'Ayse Demir',      'Nurse'),
((SELECT team_id FROM response_teams WHERE team_name = 'Charlie Team'), 'Andreas Christou', 'Fire captain'),
((SELECT team_id FROM response_teams WHERE team_name = 'Charlie Team'), 'Hasan Yilmaz',    'Firefighter');

INSERT INTO tasks (team_id, assigned_to, created_by, title, status) VALUES
((SELECT team_id FROM response_teams WHERE team_name = 'Alpha Team'),
 (SELECT member_id FROM team_members WHERE full_name = 'Elena Ioannou'),
 (SELECT MIN(user_id) FROM users), 'Search collapsed buildings in the old town', 'In progress'),
((SELECT team_id FROM response_teams WHERE team_name = 'Charlie Team'),
 (SELECT member_id FROM team_members WHERE full_name = 'Andreas Christou'),
 (SELECT MIN(user_id) FROM users), 'Hold the fire line on the north ridge', 'Pending');

INSERT INTO resources (resource_name, category, quantity_available, unit) VALUES
('Water Bottles', 'Food and water', 5000, 'bottles'),
('Medicine Kits', 'Medical',         300, 'kits'),
('Tents',         'Shelter',          150, 'tents'),
('Food Packs',    'Food and water',  2000, 'packs');

-- relief given so far (the stock trigger takes each item out of stock)
DO $$
DECLARE
    u   INT := (SELECT MIN(user_id) FROM users);
    sh1 INT := (SELECT shelter_id FROM shelters WHERE shelter_name = 'Sports Hall Shelter');
    sh2 INT := (SELECT shelter_id FROM shelters WHERE shelter_name = 'City Hall Shelter');
    sh3 INT := (SELECT shelter_id FROM shelters WHERE shelter_name = 'School Shelter');
    water INT := (SELECT resource_id FROM resources WHERE resource_name = 'Water Bottles');
    meds  INT := (SELECT resource_id FROM resources WHERE resource_name = 'Medicine Kits');
    tents INT := (SELECT resource_id FROM resources WHERE resource_name = 'Tents');
    food  INT := (SELECT resource_id FROM resources WHERE resource_name = 'Food Packs');
    v_ali  INT := (SELECT victim_id FROM victims WHERE full_name = 'Ali Hassan');
    v_ziad INT := (SELECT victim_id FROM victims WHERE full_name = 'Ziad Karim');
    v_sara INT := (SELECT victim_id FROM victims WHERE full_name = 'Sara Ahmed');
    v_omar INT := (SELECT victim_id FROM victims WHERE full_name = 'Omar Khalid');
    v_lina INT := (SELECT victim_id FROM victims WHERE full_name = 'Lina Yusuf');
    v_free INT;
BEGIN
    CALL distribute_relief(v_ali,  sh1, u, water, 12);
    CALL distribute_relief(v_ziad, sh1, u, water, 6);
    CALL distribute_relief(v_sara, sh2, u, meds, 2);
    CALL distribute_relief(v_omar, sh2, u, tents, 1);
    CALL distribute_relief(v_lina, sh3, u, food, 5);

    -- Example UPDATEs from the old file
    -- (Mona Saeed was moved to the School Shelter and rescued; 50 tents were written off)
    UPDATE victims SET assistance_status = 'Assisted' WHERE full_name = 'Mona Saeed';
    CALL admit_to_shelter(sh3, 1, v_free);
    UPDATE resources SET quantity_available = quantity_available - 50 WHERE resource_name = 'Tents';
END $$;

COMMIT;
