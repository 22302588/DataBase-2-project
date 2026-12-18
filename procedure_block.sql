-- PROCEDURE 1: record a relief distribution + one item in a single transaction
-- (the stock trigger validates and deducts; if it raises an error, everything is rolled back)
CREATE OR REPLACE PROCEDURE distribute_relief(
    p_victim_id INT,
    p_shelter_id INT,
    p_user_id INT,
    p_resource_id INT,
    p_quantity INT)
LANGUAGE plpgsql AS $$
DECLARE
    v_dist_id INT;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM victims WHERE victim_id = p_victim_id) THEN
        RAISE EXCEPTION 'Victim % not found', p_victim_id;
    END IF;

    INSERT INTO relief_distributions (victim_id, shelter_id, recorded_by)
    VALUES (p_victim_id, p_shelter_id, p_user_id)
    RETURNING distribution_id INTO v_dist_id;

    INSERT INTO distribution_items (distribution_id, resource_id, quantity)
    VALUES (v_dist_id, p_resource_id, p_quantity);
END;
$$;


-- PROCEDURE 2: register a new victim (refuses resolved disasters) and return the new id
CREATE OR REPLACE PROCEDURE register_victim(
    p_disaster_id INT,
    p_full_name VARCHAR,
    p_age INT,
    p_contact VARCHAR,
    p_injury_status VARCHAR,
    p_user_id INT,
    INOUT p_victim_id INT DEFAULT NULL)
LANGUAGE plpgsql AS $$
DECLARE
    v_status VARCHAR;
BEGIN
    SELECT status INTO v_status FROM disasters WHERE disaster_id = p_disaster_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Disaster % not found', p_disaster_id;
    ELSIF v_status = 'Resolved' THEN
        RAISE EXCEPTION 'Disaster % is already resolved: new victims cannot be registered', p_disaster_id;
    END IF;

    INSERT INTO victims (disaster_id, full_name, age, contact, injury_status, registered_by)
    VALUES (p_disaster_id, p_full_name, p_age, p_contact, p_injury_status, p_user_id)
    RETURNING victim_id INTO p_victim_id;
END;
$$;


-- PROCEDURE 3: change a disaster's status; when 'Resolved', release its deployed teams
CREATE OR REPLACE PROCEDURE update_disaster_status(
    p_disaster_id INT,
    p_new_status VARCHAR,
    OUT p_teams_released INT)
LANGUAGE plpgsql AS $$
BEGIN
    IF p_new_status NOT IN ('Active', 'Contained', 'Resolved') THEN
        RAISE EXCEPTION 'Invalid status: % (use Active, Contained or Resolved)', p_new_status;
    END IF;

    UPDATE disasters SET status = p_new_status WHERE disaster_id = p_disaster_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Disaster % not found', p_disaster_id;
    END IF;

    p_teams_released := 0;
    IF p_new_status = 'Resolved' THEN
        UPDATE response_teams SET status = 'Available'
        WHERE disaster_id = p_disaster_id AND status = 'Deployed';
        GET DIAGNOSTICS p_teams_released = ROW_COUNT;
    END IF;
END;
$$;


-- PROCEDURE 4: admit people to a shelter (capacity check) and return the places left
CREATE OR REPLACE PROCEDURE admit_to_shelter(
    p_shelter_id INT,
    p_people INT,
    OUT p_free_space INT)
LANGUAGE plpgsql AS $$
DECLARE
    v_free INT;
BEGIN
    IF p_people IS NULL OR p_people <= 0 THEN
        RAISE EXCEPTION 'Number of people must be positive';
    END IF;

    SELECT capacity - current_occupancy INTO v_free
    FROM shelters WHERE shelter_id = p_shelter_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Shelter % not found', p_shelter_id;
    ELSIF p_people > v_free THEN
        RAISE EXCEPTION 'Shelter % has only % free places: cannot admit % people',
                        p_shelter_id, v_free, p_people;
    END IF;

    UPDATE shelters SET current_occupancy = current_occupancy + p_people
    WHERE shelter_id = p_shelter_id;
    p_free_space := v_free - p_people;
END;
$$;


-- PROCEDURE 5: add stock to a resource and return the new quantity
CREATE OR REPLACE PROCEDURE restock_resource(
    p_resource_id INT,
    p_quantity INT,
    OUT p_new_stock INT)
LANGUAGE plpgsql AS $$
BEGIN
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Restock quantity must be positive';
    END IF;

    UPDATE resources SET quantity_available = quantity_available + p_quantity
    WHERE resource_id = p_resource_id
    RETURNING quantity_available INTO p_new_stock;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resource % not found', p_resource_id;
    END IF;
END;
$$;


-- PROCEDURE 6: summary statistics of one disaster (results come back as OUT parameters)
CREATE OR REPLACE PROCEDURE disaster_summary(
    p_disaster_id INT,
    OUT disaster_title VARCHAR,
    OUT total_victims BIGINT,
    OUT assisted_victims BIGINT,
    OUT total_teams BIGINT,
    OUT total_shelters BIGINT,
    OUT shelter_capacity BIGINT,
    OUT items_distributed BIGINT)
LANGUAGE plpgsql AS $$
BEGIN
    SELECT d.disaster_name INTO disaster_title
    FROM disasters d WHERE d.disaster_id = p_disaster_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Disaster % not found', p_disaster_id;
    END IF;

    SELECT COUNT(*), COUNT(*) FILTER (WHERE v.assistance_status = 'Assisted')
      INTO total_victims, assisted_victims
    FROM victims v WHERE v.disaster_id = p_disaster_id;

    SELECT COUNT(*) INTO total_teams
    FROM response_teams t WHERE t.disaster_id = p_disaster_id;

    SELECT COUNT(*), COALESCE(SUM(s.capacity), 0)
      INTO total_shelters, shelter_capacity
    FROM shelters s WHERE s.disaster_id = p_disaster_id;

    SELECT COALESCE(SUM(i.quantity), 0) INTO items_distributed
    FROM distribution_items i
    JOIN relief_distributions rd ON rd.distribution_id = i.distribution_id
    JOIN victims v ON v.victim_id = rd.victim_id
    WHERE v.disaster_id = p_disaster_id;
END;
$$;


--EXTRA:reusable report view 
CREATE OR REPLACE VIEW v_disater_overview AS 
SELECT d.disaster_id, d.disaster_name, d.disaster_type, d.severity, d.status,
    COUNT(DISTINCT v.victims_id) AS victims,
    COUNT(DISTINCT t.team_id) AS teams,
    COUNT(DISTINCT s.shelter_id) AS shelters
FROM disasters d 
LEFT JOIN victims v ON v.disaster_id = d.disaster_id 
LEFT JOIN response_teams t ON t.disaster_id = d.disaster_id 
LEFT JOIN shelters s ON s.disaster_id = d.disaster_id
GROUP BY d.disaster_id, d.disaster_name, d.disaster_type, d.severity, d.status;
    
