-- Migration 011: Kangeiko (寒稽古) winter training campaign, January 2027
--
-- Run by hand (MySQL Workbench, see dojogo-api/RUN_MIGRATIONS_IN_WORKBENCH.md), like 009.
-- The app shows the newest active campaign (GetCampaignLeaderboard: is_active, latest
-- start_date), so this one replaces the sakura campaign once inserted; the old one is
-- also marked inactive below.
--
-- Scoring (GetCampaignLeaderboard, campaigns starting 2027-01-01 or later): each day's swings
-- count once, or DOUBLE from the 3rd day in a row until the streak breaks (a day counts
-- with at least one swing). Needs the backend change in GetCampaignLeaderboard deployed.
--
-- Description drafted with the user (2026-12-09); prize: KIKENTAI bokken bag + avatar tare for top 3 and 2,027 points (2026-12-16; editable later).

UPDATE campaigns SET is_active = FALSE WHERE name = 'Sugiyama Suburi Challenge';

INSERT INTO campaigns (name, description, rules, prize, prize_url, start_date, end_date, created_by)
VALUES (
    'Kangeiko 寒稽古',
    'Happy New Year, kenshis! Kangeiko (寒稽古) is winter training: in the coldest days of the year, we show up and swing anyway. From January 5 to Daikan (大寒) on the 20th, let''s start 2027 by training together every day. Three days in a row and your swings count double, so even on the coldest mornings, a few suburi keep your streak alive. Thank you for training with DojoGo this year. Let''s make the next one even stronger.',
    'Train 3 days in a row and your swings count double. A day counts with at least one swing. Doubles last until you miss a day; then start again. January 5 to January 20.',
    '#1: a KIKENTAI bokken bag, made to carry a tachi and kodachi pair (photos coming soon).

Top 3, and everyone who reaches 2,027 points: a tare for your DojoGo avatar.',
    NULL,
    '2027-01-05',
    '2027-01-20',
    'google-oauth2|109014600756206092446'
);
