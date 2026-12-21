-- =====================================================================
-- 07  MANAGEMENT QUERIES  (from the team's select.sql)
-- The staff "Reports" page in the app reads this file: every block that starts with
-- a line "-- Qn. Title" is shown there with its result. Keep that line format.
-- Fixes made to the original:
--   Q1  'serious' -> 'Serious' (the stored value is capitalised, so it never matched)
--   Q2  NULLIF so a shelter with capacity 0 cannot cause a division by zero
--   Q8  u.full_name -> u.username (the users table has no full_name column)
-- =====================================================================

-- Q1. Victims per disaster with injury breakdown (JOIN, GROUP BY, COUNT)
SELECT d.disaster_name,
       COUNT(v.victim_id) AS total_victims,
       COUNT(*) FILTER (WHERE v.injury_status = 'Critical') AS critical,
       COUNT(*) FILTER (WHERE v.injury_status = 'Serious') AS serious,
       COUNT(*) FILTER (WHERE v.assistance_status = 'Assisted') AS assisted
FROM disasters d
LEFT JOIN victims v ON v.disaster_id = d.disaster_id
GROUP BY d.disaster_name
ORDER BY total_victims DESC;

-- Q2. Shelter occupancy percentage (JOIN, ORDER BY, arithmetic)
SELECT s.shelter_name, d.disaster_name, s.capacity, s.current_occupancy,
       ROUND(100.0 * s.current_occupancy / NULLIF(s.capacity, 0), 1) AS occupancy_pct
FROM shelters s
JOIN disasters d ON d.disaster_id = s.disaster_id
ORDER BY occupancy_pct DESC;

-- Q3. Total quantity distributed per resource (JOIN, SUM, GROUP BY)
SELECT r.resource_name, r.category,
       SUM(i.quantity) AS total_distributed,
       r.quantity_available AS remaining_stock
FROM resources r
JOIN distribution_items i ON i.resource_id = r.resource_id
GROUP BY r.resource_id, r.resource_name, r.category, r.quantity_available
ORDER BY total_distributed DESC;

-- Q4. Disasters with more victims than the average (subquery)
SELECT d.disaster_name, COUNT(v.victim_id) AS victims
FROM disasters d
JOIN victims v ON v.disaster_id = d.disaster_id
GROUP BY d.disaster_id, d.disaster_name
HAVING COUNT(v.victim_id) > (
        SELECT AVG(cnt) FROM (SELECT COUNT(*) AS cnt FROM victims GROUP BY disaster_id) x);

-- Q5. Teams with number of members per disaster (LEFT JOIN, COUNT)
SELECT d.disaster_name, t.team_name, t.team_type, t.status,
       COUNT(m.member_id) AS members
FROM response_teams t
JOIN disasters d ON d.disaster_id = t.disaster_id
LEFT JOIN team_members m ON m.team_id = t.team_id
GROUP BY d.disaster_name, t.team_id, t.team_name, t.team_type, t.status
ORDER BY d.disaster_name, members DESC;

-- Q6. Resources with stock below the average stock (subquery, AVG)
SELECT resource_name, category, quantity_available
FROM resources
WHERE quantity_available < (SELECT AVG(quantity_available) FROM resources)
ORDER BY quantity_available;

-- Q7. Victims who have not received any relief yet (NOT EXISTS subquery)
SELECT v.full_name, v.age, v.injury_status, d.disaster_name
FROM victims v
JOIN disasters d ON d.disaster_id = v.disaster_id
WHERE NOT EXISTS (SELECT 1 FROM relief_distributions rd WHERE rd.victim_id = v.victim_id)
ORDER BY CASE v.injury_status WHEN 'Critical' THEN 1 WHEN 'Serious' THEN 2 ELSE 3 END;

-- Q8. Distributions recorded per user and group (multi-table JOIN, COUNT)
SELECT u.username, g.group_name, COUNT(rd.distribution_id) AS distributions_recorded
FROM users u
JOIN user_groups g ON g.group_id = u.group_id
LEFT JOIN relief_distributions rd ON rd.recorded_by = u.user_id
GROUP BY u.user_id, u.username, g.group_name
ORDER BY distributions_recorded DESC;
