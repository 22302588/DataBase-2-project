-- =====================================================================
-- 03  FUNCTIONS AND TRIGGERS  (PostgreSQL PL/pgSQL)
-- Ported from the team's functions.sql, which was written for an earlier
-- schema (Victim.shelter_id, Disaster.severity INT, Location table).
-- Safe to run more than once. Run after 01_schema.sql.
-- =====================================================================

-- F1: people currently in a shelter
-- (the current schema stores this in shelters.current_occupancy)
CREATE OR REPLACE FUNCTION shelter_occupancy(p_shelter_id INT)
RETURNS INT AS $$
DECLARE
    total INT;
BEGIN
    SELECT current_occupancy INTO total FROM shelters WHERE shelter_id = p_shelter_id;
    RETURN total;                                   -- NULL when the shelter does not exist
END;
$$ LANGUAGE plpgsql;

-- F2: free places left in a shelter
CREATE OR REPLACE FUNCTION shelter_available(p_shelter_id INT)
RETURNS INT AS $$
DECLARE
    cap INT;
BEGIN
    SELECT capacity INTO cap FROM shelters WHERE shelter_id = p_shelter_id;
    RETURN cap - shelter_occupancy(p_shelter_id);
END;
$$ LANGUAGE plpgsql;

-- F3: risk level text from severity
-- (severity is now text: Low / Medium / High / Critical)
CREATE OR REPLACE FUNCTION risk_level(p_severity VARCHAR)
RETURNS VARCHAR AS $$
BEGIN
    RETURN CASE p_severity
        WHEN 'Critical' THEN 'CRITICAL'
        WHEN 'High'     THEN 'HIGH'
        WHEN 'Medium'   THEN 'MEDIUM'
        ELSE 'LOW'
    END;
END;
$$ LANGUAGE plpgsql;

-- T1: block a shelter from holding more people than its capacity
-- (the old trigger guarded INSERT into Victim; occupancy now lives on shelters)
CREATE OR REPLACE FUNCTION check_shelter_capacity()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.current_occupancy > NEW.capacity THEN
        RAISE EXCEPTION 'Shelter "%" is full: % people but capacity is %',
                        NEW.shelter_name, NEW.current_occupancy, NEW.capacity;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_check_shelter_capacity ON shelters;
CREATE TRIGGER trg_check_shelter_capacity
BEFORE INSERT OR UPDATE ON shelters
FOR EACH ROW EXECUTE FUNCTION check_shelter_capacity();

-- T2: stock trigger  (procedure distribute_relief relies on it)
--   INSERT of a distribution item  -> take the quantity out of stock, refuse if not enough
--   DELETE of a distribution item  -> put the quantity back
--   UPDATE of a distribution item  -> put the old quantity back, take the new one
CREATE OR REPLACE FUNCTION update_stock_on_distribution()
RETURNS TRIGGER AS $$
DECLARE
    r_name VARCHAR;
BEGIN
    IF TG_OP = 'DELETE' THEN
        UPDATE resources SET quantity_available = quantity_available + OLD.quantity
        WHERE resource_id = OLD.resource_id;
        RETURN OLD;
    END IF;

    IF TG_OP = 'UPDATE' THEN
        UPDATE resources SET quantity_available = quantity_available + OLD.quantity
        WHERE resource_id = OLD.resource_id;
    END IF;

    UPDATE resources SET quantity_available = quantity_available - NEW.quantity
    WHERE resource_id = NEW.resource_id AND quantity_available >= NEW.quantity;
    IF NOT FOUND THEN
        SELECT resource_name INTO r_name FROM resources WHERE resource_id = NEW.resource_id;
        RAISE EXCEPTION 'Not enough "%" in stock', COALESCE(r_name, 'unknown resource');
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_update_stock ON distribution_items;
CREATE TRIGGER trg_update_stock
AFTER INSERT OR UPDATE OR DELETE ON distribution_items
FOR EACH ROW EXECUTE FUNCTION update_stock_on_distribution();
