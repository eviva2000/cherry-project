-- Runs once, when the data volume is first created.
-- The test database is separate so tests never write to cherry_app_dev (AC-3.2).
CREATE DATABASE cherry_app_test OWNER app;
