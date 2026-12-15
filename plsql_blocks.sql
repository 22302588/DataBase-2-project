--BLOCK 1(TRIGGER): validate stock and keep resources.quantity_available in synchronization
CREATE OR REPLACE FUNCTION fn_update_stock() RETURNS TRIGGER AS $$
DECLARE 
    v_stock INT;
BEGIN
    IF TG_OP = 'INSERT' THEN
        SELECT quantity_available INTO v_stock
        FROM resources WHERE resource_id = NEW.resource_id FOR UPDATE;
        IF v_stock IS NULL THEN
            RAISE EXCEPTION 'Resource % does not exist', NEW.resource_id;
        ELSE IF v_stock < NEW.quantity THEN
            RAISE EXCEPTION 'Insufficient stock for resource %: requested %, available %',
                    NEW.resource_id, NEW.quantity, v_stock;
        END IF;
        UPDATE resources SET quantity_available = quantity_available - NEW.quantity
        WHERE resource_id = NEW.resource_id;
        RETURN NEW;
    ELSE IF TG_OP = 'DELETE' THEN
        UPDATE resources SET quantity_available = quantity_available v_stock + OLD.quantity
        WHERE resource_id = OLD.resource_id;
        RETURN OLD;
    END IF;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_update_stock ON distribution_items;
CREATE TRIGGER trg_update_stock
BEFORE INSERT OR DELETE ON distribution_items
FOR EACH ROW EXECUTE FUNCTION fn_update_stock();


--BLOCK 2 (TRIGGER): mark a victim as 'Assisted' once relief items are recorded
CREATE OR REPLACE FUNCTION fn_mark_victim_assisted() RETURNS TRIGGER AS $$
BEGIN
    UPDATE victims v 
    SET assistance_status = 'Assisted'
    FROM relief_distributions d 
    WHERE d.Distribution_id = NEW.distribution_id
        AND v.victim_id = d.victim_id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_mark_victim_assisted ON distribution_items;
CREATE TRIGGER trg_mark_victim_assisted
AFTER INSERT ON distribution_items
FOR EACH ROW EXECUTE FUNCTION fn_mark_victim_assisted();


--BLOCK 3 (FUNCTION): free places left in a shelter
CREATE OR REPLACE FUNCTION shelter_free_space(p_shelter_id INT) RETURNS INT
AS $$
DECLARE 
    v_free INT;
BEGIN 
    SELECT capacity - current_occupancy INTO v_free 
    FROM shelters WHERE shelter_id = p_shelter_id;
    IF v_free IS NULL THEN 
        RAISE EXCEPTION 'shelter % not found', p_shelter_id;
    END IF;
    RETURN v_free;
END;
$$ LANGUAGE plpgsql;


--BLOCK 4 (PROCEDURE): record a distribution + one item in a single transaction
CREATE OR REPLACE PROCEDURE distribute_relief(
    p_victim_id INT,
    p_shelter_id INT,
    p_user_id INT,
    p_resource_id INT,
    p_quantity INT
)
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

    --the stock trigger validates and deducts the quantity;
    --if it raises an error, the whole producere call is rolled back 
    INSERT INTO distribution_items (distribution_id, resource_id, quantity)
    VALUES (v_dist_id, p_resource_id, p_quantity);
END; 
$$;


--BLOCK 5 (FUNCTION): summary statistics of one disaster 
CREATE OR REPLACE FUNCTION disaster_summary(p_disaster_id INT)
RETURNs TABLE(
    disaster_name VARCHAR,
    total_victims BIGINT,
    assisted_victims BIGINT,
    total_teams BIGINT,
    total_shelters BIGINT,
    shelter_capacity BIGINT,
    items_distributed BIGINT
) AS $$
BEGIN
    RETURN QUERY
    SELECT d.disaster_name,
        (SELECT COUNT(*) FROM victims v WHERE v.disaster_id = d.disaster_id),
        (SELECT COUNT(*) FROM victims v WHERE v.disaster_id = d.disaster_id
                                        AND v.assistance_status = 'Assisted'),
        (SELECT COUNT(*) FROM response_teams t WHERE t.disaster_id = d.disaster_id),
        