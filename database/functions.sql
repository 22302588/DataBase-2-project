-- FUNCTION CODE (PostgreSQL PL/pgSQL) - run after queries.sql

-- F1: people currently in a shelter
CREATE OR REPLACE FUNCTION shelter_occupancy(p_shelter_id INT)
RETURNS INT AS $$
DECLARE
    total INT;
BEGIN
    SELECT COUNT(*) INTO total FROM Victim WHERE shelter_id = p_shelter_id;
    RETURN total;
END;
$$ LANGUAGE plpgsql;

-- F2: free places left in a shelter
CREATE OR REPLACE FUNCTION shelter_available(p_shelter_id INT)
RETURNS INT AS $$
DECLARE
    cap INT;
BEGIN
    SELECT capacity INTO cap FROM Shelter WHERE shelter_id = p_shelter_id;
    RETURN cap - shelter_occupancy(p_shelter_id);
END;
$$ LANGUAGE plpgsql;

-- F3: risk level text from severity
CREATE OR REPLACE FUNCTION risk_level(p_severity INT)
RETURNS VARCHAR AS $$
BEGIN
    RETURN CASE
        WHEN p_severity >= 5 THEN 'CRITICAL'
        WHEN p_severity >= 3 THEN 'HIGH'
        ELSE 'LOW'
    END;
END;
$$ LANGUAGE plpgsql;

-- P1: move a victim into a shelter (only if there is space)
CREATE OR REPLACE PROCEDURE assign_victim_to_shelter(p_victim_id INT, p_shelter_id INT)
AS $$
BEGIN
    IF shelter_available(p_shelter_id) > 0 THEN
        UPDATE Victim SET shelter_id = p_shelter_id WHERE victim_id = p_victim_id;
        RAISE NOTICE 'Victim assigned to shelter';
    ELSE
        RAISE NOTICE 'Shelter is full';
    END IF;
END;
$$ LANGUAGE plpgsql;

-- T1: block inserting a victim into a full shelter
CREATE OR REPLACE FUNCTION check_shelter_capacity()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.shelter_id IS NOT NULL AND shelter_available(NEW.shelter_id) <= 0 THEN
        RAISE EXCEPTION 'Shelter is full';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_check_shelter_capacity ON Victim;
CREATE TRIGGER trg_check_shelter_capacity
BEFORE INSERT ON Victim
FOR EACH ROW EXECUTE FUNCTION check_shelter_capacity();

-- V1: summary view for each disaster
CREATE OR REPLACE VIEW v_disaster_summary AS
SELECT d.disaster_id, d.type, risk_level(d.severity) AS risk, l.city,
       (SELECT COUNT(*) FROM Victim v WHERE v.disaster_id = d.disaster_id)         AS victims,
       (SELECT COUNT(*) FROM TeamAssignment a WHERE a.disaster_id = d.disaster_id) AS teams
FROM Disaster d
JOIN Location l ON d.location_id = l.location_id;

-- TESTS
SELECT shelter_id, name, shelter_occupancy(shelter_id) AS occupied,
       shelter_available(shelter_id) AS free_places
FROM Shelter;

SELECT type, severity, risk_level(severity) AS risk FROM Disaster;

CALL assign_victim_to_shelter(5, 1);

SELECT * FROM v_disaster_summary;
