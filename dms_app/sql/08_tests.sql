-- =====================================================================
-- 08  TESTS / DEMO CALLS
-- The TESTS block of the team's functions.sql, ported, plus a call for each procedure.
-- Run after 06_insert_sample_data.sql. These calls CHANGE data a little (they admit
-- people, add stock...), so run them once for the demo, not repeatedly.
-- =====================================================================

-- functions: occupancy and free places in every shelter
SELECT shelter_id, shelter_name, shelter_occupancy(shelter_id) AS occupied,
       shelter_available(shelter_id) AS free_places
FROM shelters;

-- function: risk level text from severity
SELECT disaster_name, severity, risk_level(severity) AS risk FROM disasters;

-- CALL does not accept subqueries as arguments, so ids are read into variables in a DO block.
-- procedures 7, 6, 5 and 2 in one go (results appear as NOTICE lines)
DO $$
DECLARE
    v_mona  INT := (SELECT victim_id FROM victims WHERE full_name = 'Mona Saeed');
    sh_city INT := (SELECT shelter_id FROM shelters WHERE shelter_name = 'City Hall Shelter');
    d_nic   INT := (SELECT disaster_id FROM disasters WHERE disaster_name = 'Nicosia Earthquake');
    d_kyr   INT := (SELECT disaster_id FROM disasters WHERE disaster_name = 'Kyrenia Wildfire');
    r_tents INT := (SELECT resource_id FROM resources WHERE resource_name = 'Tents');
    u       INT := (SELECT MIN(user_id) FROM users);
    t VARCHAR; a BIGINT; b BIGINT; c BIGINT; d BIGINT; e BIGINT; f BIGINT;
    v_stock INT;
    v_new_victim INT;
BEGIN
    -- procedure 7: move a victim into a shelter (only if there is space)
    CALL assign_victim_to_shelter(v_mona, sh_city);

    -- procedure 6: statistics of one disaster (OUT parameters)
    CALL disaster_summary(d_nic, t, a, b, c, d, e, f);
    RAISE NOTICE '% | victims % | assisted % | teams % | shelters % | capacity % | items given %', t, a, b, c, d, e, f;

    -- procedure 5: add stock
    CALL restock_resource(r_tents, 100, v_stock);
    RAISE NOTICE 'Tents in stock after restock: %', v_stock;

    -- procedure 2: register a victim (a resolved disaster would be refused)
    CALL register_victim(d_kyr, 'Test Person', 30, NULL, 'Minor', u, v_new_victim);
    RAISE NOTICE 'New victim id: %', v_new_victim;
END $$;

-- views
SELECT * FROM v_disaster_summary;
SELECT * FROM v_disaster_overview;

-- the stock trigger refuses to give out more than is in stock (this must fail with
-- 'Not enough "Tents" in stock' -- remove the leading dashes to try it)
-- DO $$
-- DECLARE
--   v INT := (SELECT MIN(victim_id) FROM victims);  s INT := (SELECT MIN(shelter_id) FROM shelters);
--   u INT := (SELECT MIN(user_id) FROM users);
--   r INT := (SELECT resource_id FROM resources WHERE resource_name = 'Tents');
-- BEGIN
--   CALL distribute_relief(v, s, u, r, 999999);
-- END $$;
