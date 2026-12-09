-- Migration 011: Kangeiko (寒稽古) winter training campaign, January 2027
--
-- Run by hand (MySQL Workbench, see dojogo-api/RUN_MIGRATIONS_IN_WORKBENCH.md), like 009.
-- The app shows the newest active campaign (GetCampaignLeaderboard: is_active, latest
-- start_date), so this one replaces the sakura campaign once inserted; the old one is
-- also marked inactive below.
--
-- Scoring (GetCampaignLeaderboard, campaigns starting 2027-01-01 or later): each day's swings
-- count once, or DOUBLE from the 3rd day in a row until the streak breaks (any session that
-- day counts as a day trained). Needs the backend change in GetCampaignLeaderboard deployed.
--
-- EDIT BEFORE RUNNING: description (your voice), prize, and the dates if you want others.

UPDATE campaigns SET is_active = FALSE WHERE name = 'Sugiyama Suburi Challenge';

INSERT INTO campaigns (name, description, rules, prize, prize_url, start_date, end_date, created_by)
VALUES (
    'Kangeiko 寒稽古',
    'Kangeiko is winter training: in the coldest weeks of the year, kendoka show up every day and train through the cold. Let''s do it together, starting the new year strong and finishing on Daikan (大寒), the coldest day of the year.',
    'Train 3 days in a row and your swings count double. Doubles last until you miss a day; then start again. January 5 to January 20.',
    'Prize in progress — stay tuned!',
    NULL,
    '2027-01-05',
    '2027-01-20',
    'google-oauth2|109014600756206092446'
);
