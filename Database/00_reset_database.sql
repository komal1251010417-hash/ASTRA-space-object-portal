-- =====================================================================
-- 00_reset_database.sql          *** DESTRUCTIVE ***
-- Deletes the entire orbital_debris_db database and ALL its data.
-- Use only on your own development machine when you want a clean start.
-- Normal workflow never runs this file. To rebuild from scratch:
--     SOURCE 00_reset_database.sql;
--     SOURCE 01_create_tables.sql;
-- =====================================================================
DROP DATABASE IF EXISTS orbital_debris_db;
