-- =====================================================================
-- 05  VIEWS
-- Safe to run more than once. Run after 03_functions_triggers.sql.
-- =====================================================================

-- V1: summary view for each disaster (port of v_disaster_summary from functions.sql)
CREATE OR REPLACE VIEW v_disaster_summary AS
SELECT d.disaster_id, d.disaster_name, d.disaster_type, risk_level(d.severity) AS risk, d.location,
       (SELECT COUNT(*) FROM victims v        WHERE v.disaster_id = d.disaster_id) AS victims,
       (SELECT COUNT(*) FROM response_teams t WHERE t.disaster_id = d.disaster_id) AS teams
FROM disasters d;

-- V2: reusable report view (from procedure_block.sql)
-- fixed: the name was spelled "v_disater_overview" and the column "v.victims_id" does not exist
CREATE OR REPLACE VIEW v_disaster_overview AS
SELECT d.disaster_id, d.disaster_name, d.disaster_type, d.severity, d.status,
       COUNT(DISTINCT v.victim_id)  AS victims,
       COUNT(DISTINCT t.team_id)    AS teams,
       COUNT(DISTINCT s.shelter_id) AS shelters
FROM disasters d
LEFT JOIN victims v        ON v.disaster_id = d.disaster_id
LEFT JOIN response_teams t ON t.disaster_id = d.disaster_id
LEFT JOIN shelters s       ON s.disaster_id = d.disaster_id
GROUP BY d.disaster_id, d.disaster_name, d.disaster_type, d.severity, d.status;
