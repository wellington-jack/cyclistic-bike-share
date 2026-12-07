/* ============================================================================
   CYCLISTIC BIKE-SHARE CASE STUDY
   All BigQuery SQL, in the order the work was done

   Wellington Jack  ·  Business Analyst
   Data: Divvy trip data, November 2025 - October 2026 (6,294,451 raw rides)
   Project: cyclistic-analysis-515001   Dataset: divvy_trips

   PREPARE  01-05  load the twelve monthly CSV files and inspect them
   PROCESS  06-12  investigate eight data issues, build and audit the clean table
   ANALYSE  13-20  compare members and casual riders
   SHARE    21-23  build and export the summary table for Tableau

   The numbering follows the order the work was done, including the queries
   that turned out to be wrong, because those are how the problems were found.
   ============================================================================ */


-- ===========================================================================
-- 01_create_dataset
-- ===========================================================================

-- 01_create_dataset.sql
CREATE SCHEMA IF NOT EXISTS `cyclistic-analysis-515001.divvy_trips`
OPTIONS (location = 'US');

-- ===========================================================================
-- 02_create_external_table
-- ===========================================================================

-- 02_create_external_table.sql
CREATE OR REPLACE EXTERNAL TABLE `cyclistic-analysis-515001.divvy_trips.trips_external`
OPTIONS (
  format = 'CSV',
  uris = ['gs://cyclistic-divvy-raw-wjack/*.csv']
);

-- ===========================================================================
-- 03_inspect_structure
-- ===========================================================================

-- 03_inspect_structure.sql
SELECT column_name, data_type
FROM `cyclistic-analysis-515001.divvy_trips.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'trips_external'
ORDER BY ordinal_position;

-- ===========================================================================
-- 04_create_raw_text_table
-- ===========================================================================

CREATE OR REPLACE EXTERNAL TABLE `cyclistic-analysis-515001.divvy_trips.trips_raw_text` (
  ride_id STRING, rideable_type STRING, started_at STRING, ended_at STRING,
  start_station_name STRING, start_station_id STRING,
  end_station_name STRING, end_station_id STRING,
  start_lat STRING, start_lng STRING, end_lat STRING, end_lng STRING,
  member_casual STRING
)
OPTIONS (
  format = 'CSV',
  skip_leading_rows = 1,
  uris = ['gs://cyclistic-divvy-raw-wjack/*.csv']
);

-- ===========================================================================
-- 05_sample_each_month
-- ===========================================================================

-- 05_sample_each_month.sql
-- Show the first 5 rides of each monthly file, to compare the 12 months.

WITH rides_with_month AS (
  -- Label each ride with the month of the file it came from
  SELECT
    REGEXP_EXTRACT(_FILE_NAME, r'(\d{6})-divvy-tripdata\.csv$') AS file_month,
    ride_id,
    rideable_type,
    started_at,
    ended_at,
    start_station_name,
    start_station_id,
    end_station_name,
    end_station_id,
    start_lat,
    start_lng,
    end_lat,
    end_lng,
    member_casual
  FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`
),

numbered_rides AS (
  -- Number the rides within each month, earliest first
  SELECT
    rides_with_month.*,
    ROW_NUMBER() OVER (
      PARTITION BY file_month
      ORDER BY started_at, ride_id
    ) AS row_num
  FROM rides_with_month
)

-- Keep the first 5 rides of each month
SELECT
  file_month,
  ride_id,
  rideable_type,
  started_at,
  ended_at,
  start_station_name,
  start_station_id,
  end_station_name,
  end_station_id,
  start_lat,
  start_lng,
  end_lat,
  end_lng,
  member_casual
FROM numbered_rides
WHERE row_num <= 5
ORDER BY file_month, row_num;

-- ===========================================================================
-- 06_missing_values
-- ===========================================================================

-- 06_missing_values.sql
-- Count missing (NULL) values in every column across the 12 months.

SELECT
  COUNT(*)                            AS total_rows,
  COUNTIF(ride_id IS NULL)            AS missing_ride_id,
  COUNTIF(rideable_type IS NULL)      AS missing_rideable_type,
  COUNTIF(started_at IS NULL)         AS missing_started_at,
  COUNTIF(ended_at IS NULL)           AS missing_ended_at,
  COUNTIF(start_station_name IS NULL) AS missing_start_station_name,
  COUNTIF(start_station_id IS NULL)   AS missing_start_station_id,
  COUNTIF(end_station_name IS NULL)   AS missing_end_station_name,
  COUNTIF(end_station_id IS NULL)     AS missing_end_station_id,
  COUNTIF(start_lat IS NULL)          AS missing_start_lat,
  COUNTIF(start_lng IS NULL)          AS missing_start_lng,
  COUNTIF(end_lat IS NULL)            AS missing_end_lat,
  COUNTIF(end_lng IS NULL)            AS missing_end_lng,
  COUNTIF(member_casual IS NULL)      AS missing_member_casual
FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`;

-- ===========================================================================
-- 07_missing_stations_by_type
-- ===========================================================================

-- 07_missing_stations_by_type.sql
-- Count rides with and without a start station, by bike type and rider type.

SELECT
  rideable_type,
  member_casual,
  COUNT(*)                            AS total_rides,
  COUNTIF(start_station_name IS NULL) AS rides_without_start_station
FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`
GROUP BY rideable_type, member_casual
ORDER BY rideable_type, member_casual;

-- ===========================================================================
-- 08_rides_without_end_location
-- ===========================================================================

-- 08_rides_without_end_location.sql
-- Show rides that have no end location, with their ride length in minutes.

SELECT
  ride_id,
  rideable_type,
  member_casual,
  started_at,
  ended_at,
  DATETIME_DIFF(CAST(ended_at AS DATETIME), CAST(started_at AS DATETIME), MINUTE) AS ride_minutes,
  start_station_name,
  end_station_name,
  end_lat,
  end_lng
FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`
WHERE end_lat IS NULL
ORDER BY started_at;

-- ===========================================================================
-- 09_ride_length_check
-- ===========================================================================

-- 09_ride_length_check.sql
-- Group all rides by ride length to find unrealistic durations.

WITH ride_lengths AS (
  -- Calculate the length of each ride in seconds
  SELECT
    DATETIME_DIFF(CAST(ended_at AS DATETIME), CAST(started_at AS DATETIME), SECOND) AS ride_seconds,
    end_lat
  FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`
)

SELECT
  COUNT(*)                                                      AS total_rides,
  COUNTIF(ride_seconds < 0)                                     AS negative,
  COUNTIF(ride_seconds = 0)                                     AS zero,
  COUNTIF(ride_seconds > 0 AND ride_seconds < 60)               AS under_1_minute,
  COUNTIF(ride_seconds BETWEEN 60 AND 86400)                    AS from_1_min_to_24_hours,
  COUNTIF(ride_seconds > 86400)                                 AS over_24_hours,
  COUNTIF(ride_seconds > 86400 AND end_lat IS NOT NULL)         AS over_24_hours_with_end_location
FROM ride_lengths;

-- ===========================================================================
-- 10_duplicate_rides
-- ===========================================================================

-- 10_duplicate_rides.sql
-- Find ride_ids that appear more than once, and show which file each copy comes from.

WITH rides AS (
  -- Label each ride with the month of the file it came from
  SELECT
    REGEXP_EXTRACT(_FILE_NAME, r'(\d{6})-divvy-tripdata\.csv$') AS file_month,
    ride_id,
    rideable_type,
    member_casual,
    started_at,
    ended_at,
    start_station_name,
    end_station_name
  FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`
),

duplicated_ids AS (
  -- Keep only ride_ids that appear more than once
  SELECT ride_id
  FROM rides
  GROUP BY ride_id
  HAVING COUNT(*) > 1
)

SELECT
  rides.file_month,
  rides.ride_id,
  rides.rideable_type,
  rides.member_casual,
  rides.started_at,
  rides.ended_at,
  rides.start_station_name,
  rides.end_station_name
FROM rides
JOIN duplicated_ids
  ON rides.ride_id = duplicated_ids.ride_id
ORDER BY rides.ride_id, rides.file_month;

-- ===========================================================================
-- 11_create_clean_table
-- ===========================================================================

-- 11_create_clean_table.sql
-- Build the cleaned table used for analysis, applying the decisions from Issues 1-8.

CREATE OR REPLACE TABLE `cyclistic-analysis-515001.divvy_trips.trips_clean` AS

WITH typed_rides AS (
  -- Part 1: give each column its proper type (Issue 1: ride_id stays text)
  SELECT
    ride_id,
    rideable_type,
    member_casual,
    CAST(started_at AS DATETIME) AS started_at,
    CAST(ended_at AS DATETIME)   AS ended_at,
    start_station_name,
    start_station_id,
    end_station_name,
    end_station_id,
    CAST(start_lat AS FLOAT64)   AS start_lat,
    CAST(start_lng AS FLOAT64)   AS start_lng,
    CAST(end_lat AS FLOAT64)     AS end_lat,
    CAST(end_lng AS FLOAT64)     AS end_lng
  FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`
),

numbered_rides AS (
  -- Part 2: number the copies of each ride (for Issue 7) and calculate ride length
  SELECT
    typed_rides.*,
    ROW_NUMBER() OVER (PARTITION BY ride_id ORDER BY started_at) AS copy_num,
    DATETIME_DIFF(ended_at, started_at, SECOND)                  AS ride_seconds
  FROM typed_rides
)

-- Part 3: add analysis columns and keep only valid rides
-- (Issue 2: rides with missing stations are kept on purpose)
SELECT
  ride_id,
  rideable_type,
  member_casual,
  started_at,
  ended_at,
  ROUND(ride_seconds / 60, 2)          AS ride_length_minutes,
  FORMAT_DATETIME('%A', started_at)    AS day_of_week,
  EXTRACT(DAYOFWEEK FROM started_at)   AS day_of_week_num,   -- 1 = Sunday … 7 = Saturday
  FORMAT_DATETIME('%Y-%m', started_at) AS ride_month,
  EXTRACT(HOUR FROM started_at)        AS start_hour,
  start_station_name,
  start_station_id,
  end_station_name,
  end_station_id,
  start_lat,
  start_lng,
  end_lat,
  end_lng
FROM numbered_rides
WHERE copy_num = 1                                 -- Issue 7: keep one copy of each ride
  AND end_lat IS NOT NULL                          -- Issue 3: exclude bikes never returned
  AND ride_seconds >= 60                           -- Issues 4 & 5: exclude negative and under-1-minute rides
  AND ride_seconds <= 86400                        -- Issue 6: exclude rides over 24 hours
  AND started_at >= DATETIME '2025-11-01'          -- Issue 8: keep only rides that started
  AND started_at <  DATETIME '2026-11-01';         --          between Nov 2025 and Oct 2026


-- ===========================================================================
-- 12_check_cleaning
-- ===========================================================================

-- 12_check_cleaning.sql
-- Count how many rows were removed for each reason and how many were kept.
-- The steps run in order, so each ride is counted once. kept_rows must be
-- 6,129,806 and everything must add up to 6,294,451.

WITH numbered_rides AS (
  -- Recreate the same steps as query 11, without filtering
  SELECT
    end_lat,
    CAST(started_at AS DATETIME) AS started_at,
    ROW_NUMBER() OVER (PARTITION BY ride_id ORDER BY started_at) AS copy_num,
    DATETIME_DIFF(CAST(ended_at AS DATETIME), CAST(started_at AS DATETIME), SECOND) AS ride_seconds
  FROM `cyclistic-analysis-515001.divvy_trips.trips_raw_text`
)

SELECT
  COUNT(*)                                                               AS raw_rows,
  COUNTIF(copy_num > 1)                                                  AS removed_duplicates,
  COUNTIF(copy_num = 1 AND end_lat IS NULL)                              AS removed_no_end_location,
  COUNTIF(copy_num = 1 AND end_lat IS NOT NULL AND ride_seconds < 60)    AS removed_under_1_minute_or_negative,
  COUNTIF(copy_num = 1 AND end_lat IS NOT NULL AND ride_seconds > 86400) AS removed_over_24_hours,
  COUNTIF(copy_num = 1 AND end_lat IS NOT NULL
          AND ride_seconds BETWEEN 60 AND 86400
          AND (started_at < DATETIME '2025-11-01' OR started_at >= DATETIME '2026-11-01'))
                                                                         AS removed_outside_period,
  (SELECT COUNT(*) FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`) AS kept_rows
FROM numbered_rides;


-- ===========================================================================
-- 13_rides_per_month
-- ===========================================================================

-- 13_rides_per_month.sql
-- Count clean rides per month, to check that all 12 months are present.

SELECT
  ride_month,
  COUNT(*) AS rides
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY ride_month
ORDER BY ride_month;

-- ===========================================================================
-- 14_rides_by_rider_type
-- ===========================================================================

-- 14_rides_by_rider_type.sql
-- Count rides by rider type and show each group's share of all rides.

SELECT
  member_casual,
  COUNT(*)                                             AS rides,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)     AS pct_of_rides
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY member_casual
ORDER BY rides DESC;

-- ===========================================================================
-- 15_ride_length_by_rider_type
-- ===========================================================================

-- 15_ride_length_by_rider_type.sql
-- Compare average and median ride length (in minutes) for members and casual riders.

SELECT
  member_casual,
  COUNT(*)                                                         AS rides,
  ROUND(AVG(ride_length_minutes), 1)                               AS avg_minutes,
  ROUND(APPROX_QUANTILES(ride_length_minutes, 100)[OFFSET(50)], 1) AS median_minutes
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY member_casual
ORDER BY member_casual;

-- ===========================================================================
-- 16_rides_by_day_of_week
-- ===========================================================================

-- 16_rides_by_day_of_week.sql
-- Count rides and average ride length per day of the week, for each rider type.

SELECT
  day_of_week_num,
  day_of_week,
  member_casual,
  COUNT(*)                           AS rides,
  ROUND(AVG(ride_length_minutes), 1) AS avg_minutes
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY day_of_week_num, day_of_week, member_casual
ORDER BY day_of_week_num, member_casual;

-- ===========================================================================
-- 17_rides_by_hour
-- ===========================================================================

-- 17_rides_by_hour.sql
-- Count rides per starting hour of the day, for each rider type.

SELECT
  start_hour,
  member_casual,
  COUNT(*) AS rides
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY start_hour, member_casual
ORDER BY start_hour, member_casual;

-- ===========================================================================
-- 18_rides_by_hour_weekday_weekend
-- ===========================================================================

-- 18_rides_by_hour_weekday_weekend.sql
-- Count rides per start hour for each rider type, separately for weekdays and weekends,
-- and show each hour's share of that group's rides.

WITH rides_with_day_type AS (
  -- Label each ride as a weekday or weekend ride
  SELECT
    member_casual,
    start_hour,
    CASE
      WHEN day_of_week_num IN (1, 7) THEN 'weekend'   -- 1 = Sunday, 7 = Saturday
      ELSE 'weekday'
    END AS day_type
  FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
)

SELECT
  day_type,
  member_casual,
  start_hour,
  COUNT(*) AS rides,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY day_type, member_casual), 1) AS pct_of_group
FROM rides_with_day_type
GROUP BY day_type, member_casual, start_hour
ORDER BY day_type, member_casual, start_hour;

-- ===========================================================================
-- 19_rides_by_month
-- ===========================================================================

-- 19_rides_by_month.sql
-- Count rides per month for each rider type, with each month's share of the group's
-- rides and the casual riders' share of that month's rides.

SELECT
  ride_month,
  member_casual,
  COUNT(*) AS rides,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY member_casual), 1) AS pct_of_group_year,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY ride_month), 1)    AS pct_of_month
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY ride_month, member_casual
ORDER BY ride_month, member_casual;

-- ===========================================================================
-- 20_rides_by_bike_type
-- ===========================================================================

-- 20_rides_by_bike_type.sql
-- Count rides and average ride length by bike type for each rider type,
-- with each bike type's share of the group's rides.

SELECT
  member_casual,
  rideable_type,
  COUNT(*)                                                                   AS rides,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY member_casual), 1) AS pct_of_group,
  ROUND(AVG(ride_length_minutes), 1)                                         AS avg_minutes
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY member_casual, rideable_type
ORDER BY member_casual, rideable_type;

-- ===========================================================================
-- 21_create_rides_summary
-- ===========================================================================

-- 21_create_rides_summary.sql  (v2: adds ride length bands)
-- Summarize clean rides by rider type, bike type, month, day, hour and ride length band.

CREATE OR REPLACE TABLE `cyclistic-analysis-515001.divvy_trips.rides_summary` AS

SELECT
  member_casual,
  rideable_type,
  ride_month,
  day_of_week_num,
  day_of_week,
  CASE
    WHEN day_of_week_num IN (1, 7) THEN 'Weekend'   -- 1 = Sunday, 7 = Saturday
    ELSE 'Weekday'
  END AS day_type,
  start_hour,

  -- Ride length band (for the distribution chart)
  CASE
    WHEN ride_length_minutes <  5  THEN '1-5 min'
    WHEN ride_length_minutes < 10  THEN '5-10 min'
    WHEN ride_length_minutes < 15  THEN '10-15 min'
    WHEN ride_length_minutes < 20  THEN '15-20 min'
    WHEN ride_length_minutes < 30  THEN '20-30 min'
    WHEN ride_length_minutes < 60  THEN '30-60 min'
    ELSE '60+ min'
  END AS ride_length_band,

  -- Sort key, so the bands appear in order rather than alphabetically
  CASE
    WHEN ride_length_minutes <  5  THEN 1
    WHEN ride_length_minutes < 10  THEN 2
    WHEN ride_length_minutes < 15  THEN 3
    WHEN ride_length_minutes < 20  THEN 4
    WHEN ride_length_minutes < 30  THEN 5
    WHEN ride_length_minutes < 60  THEN 6
    ELSE 7
  END AS ride_length_band_num,

  COUNT(*)                            AS rides,
  ROUND(SUM(ride_length_minutes), 2)  AS total_ride_minutes
FROM `cyclistic-analysis-515001.divvy_trips.trips_clean`
GROUP BY
  member_casual,
  rideable_type,
  ride_month,
  day_of_week_num,
  day_of_week,
  day_type,
  start_hour,
  ride_length_band,
  ride_length_band_num;

-- ===========================================================================
-- 22_check_rides_summary
-- ===========================================================================

-- 22_check_rides_summary.sql
-- Check that the summary table contains every clean ride.

SELECT
  COUNT(*)   AS summary_rows,
  SUM(rides) AS total_rides
FROM `cyclistic-analysis-515001.divvy_trips.rides_summary`;

-- ===========================================================================
-- 23_export_rides_summary
-- ===========================================================================

-- 23_export_rides_summary.sql
-- Display the full summary table so it can be downloaded as a CSV for Tableau.

SELECT *
FROM `cyclistic-analysis-515001.divvy_trips.rides_summary`
ORDER BY
  member_casual,
  rideable_type,
  ride_month,
  day_of_week_num,
  start_hour,
  ride_length_band_num;

