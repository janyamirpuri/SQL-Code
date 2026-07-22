WITH table_main as (
  -- This code gets us the data we need in order to pivot from rows with total page views per day per node ID per channel grouping per magazine issue into one row per day per node ID per channel grouping per magazine issue with columns corresponding to page views for 0 days (data for the day that the page was posted) to 14 days past post date (so 15 days worth including the first day)
  SELECT 
  *, 
  DATE_DIFF(DATE, PARSE_DATE("%F", regexp_replace(DIMENSION_12, "–", "-")), DAY) as x_day, #Obtaining the Days since the page has been posted
  FORMAT_DATE("%B %Y", PARSE_DATE("%F", regexp_replace(DIMENSION_12, "–", "-"))) as monthgroup, #Obtaining which Month + Year a page is a part of
  FROM ( #"From" the merged dataset that is of the format total page views per day per node ID per channel grouping per magazine issue


    -- Dataset 1 Start: Grab GA3 data from GA_Trajectory Report. 
    -- This contains the total page views per day per node ID per channel grouping per magazine issue
        SELECT  
        CHANNEL_GROUPING,
        DATE,
        DIMENSION_11,
        DIMENSION_12,
        DIMENSION_3,
        DIMENSION_4,
        PAGEVIEWS,
        "GA3" as DATASOURCE
        
      FROM `g-analytics-4-381804.ga_universal.GA_TRAJECTORYREPORT`
      -- Dataset 1 End

      UNION ALL ( # Joins Dataset 1 with Dataset 2
        -- Dataset 2 Start: Grab GA4 data for the days from July 1st to November 30th.
        -- This contains the total page views per day per node ID per channel grouping per magazine issue
        -- It is already in the same format of Trajectory Report so no transformations
        SELECT  
        CASE #So that the channels match those of the GA3
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 in ("referral", "Referral") THEN "Referral"
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 in ("cpc", "Paid Search") THEN "Paid Search"
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 in ("Direct", "PANTHEON_STRIPPED", "(none)") THEN "Direct"
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 in ("Email", "email", "newsletters",  "mail","newsletter","special_send","donor_renew", "Newsletters") THEN "Email"
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 in ("organic", "Organic Search", "Organic Shopping", "Organic Video") THEN "Organic Search"
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 in ("promo_email", "Promo emails", "Promo Emails") THEN "Promo emails"
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 in ("social", "social_owned", "Social", "Paid Social", "Organic Social") THEN "Social"
          WHEN C_SESSIONCUSTOMCHANNELGROUP_5043783334 = "Display" THEN "Display"
          ELSE "(Other)"
        END as CHANNEL_GROUPING,
        DATE,
        C_CUSTOMEVENT_NODEID as DIMENSION_11,
        C_CUSTOMEVENT_POSTDATE as DIMENSION_12,
        C_CUSTOMEVENT_ARTICLETYPE as DIMENSION_3,
        C_CUSTOMEVENT_MAGAZINEISSUE as DIMENSION_4,
        SCREEN_PAGE_VIEWS as PAGEVIEWS ,
        "GA4-1" as DATASOURCE
        
      FROM `g-analytics-4-381804.ga_universal.GAWA_GA4_CUSTOM`
      WHERE DATE < DATE("2023-12-01")
      -- Dataset 2 End
      )
  

      UNION ALL ( # Joins Datasets 1+2 with Dataset 3
        -- Dataset 3 Start: Grab GA4 data for the days from December 1st to "now'"
        -- There are 4 steps as the data is not in the right format initially
        WITH filtered as (
        -- STEP 2:  This is the code that does the unnesting of the data 
        SELECT
          -- Grab columns we care about
          -- Each Rows has the Event ID, Date of Event, Key (the title of parameter that the row refers to), the channel grouping of the event, and the actual value of the key in string format
          ID, PARSE_DATE("%Y%m%d",event_date) as DATE, key, traffic_source.medium as CHANNEL, 
          CASE
            WHEN value.string_value IS NOT NULL THEN value.string_value
            ELSE CAST(value.int_value as string)
          END AS VALUE,  
        FROM (
          -- STEP 1: This is the code that retrieves the initial data set of just page view
          -- There is no identifying information for each event. So I temporarily make an ID for each event to make sure there is not any "mixing" of data.
          -- In practice this is probably not a concern as it is unlikely for people to open the same page at the exact same time, but it can happen in theory 
          -- and potentially cause problems in data accuracy so we take preventative action by adding an event ID
          SELECT
          ROW_NUMBER() OVER (
            PARTITION BY event_name
            ORDER BY event_date asc
          ) as ID, #generation of event ID
          *, #all other columns
          FROM `g-analytics-4-381804.analytics_189463717.events_*` 
          WHERE event_name = "page_view"), #only care about the events that are a page view

        -- Unnesting the event parameters into individual rows. 
        -- https://medium.com/firebase-developers/using-the-unnest-function-in-bigquery-to-analyze-event-parameters-in-analytics-fb828f890b42 
        -- ^ refer to first animation for unnesting visual

          UNNEST(event_params) AS items #unnest the event parameters

        -- Grabbing the event parameter rows that we care about
        WHERE (key in ("articleType","postDate","nodeID","magazineIssue"))
      )
      SELECT
      -- STEP 4: Grab the Data we care about from the Group By -> Identifying Information + Page Views (counting number of events) per day per node ID per channel grouping per magazine issue
        CASE #So that the channels match those of the GA3
          WHEN CHANNEL in ("referral", "Referral") THEN "Referral"
          WHEN CHANNEL in ("cpc", "Paid Search") THEN "Paid Search"
          WHEN CHANNEL in ("Direct", "PANTHEON_STRIPPED", "(none)") THEN "Direct"
          WHEN CHANNEL in ("Email", "email", "newsletters",  "mail","newsletter","special_send","donor_renew", "Newsletters") THEN "Email"
          WHEN CHANNEL in ("organic", "Organic Search", "Organic Shopping", "Organic Video") THEN "Organic Search"
          WHEN CHANNEL in ("promo_email", "Promo emails", "Promo Emails") THEN "Promo emails"
          WHEN CHANNEL in ("social", "social_owned", "Social", "Paid Social", "Organic Social") THEN "Social"
          WHEN CHANNEL = "Display" THEN "Display"
          ELSE "(Other)"
        END as CHANNEL_GROUPING,
        DATE, nodeID as DIMENSION_11,postDate as DIMENSION_12, articleType as DIMENSION_3, magazineIssue as DIMENSION_4, count(*) as PAGEVIEWS, "GA4-2" as DATASOURCE

      FROM filtered 
      -- STEP 3a: Changes the Data Set from Multiple Rows per event, each row corresponding to a single event parameter into a data set with one row per ID with event parameters as columns
      PIVOT (
        MAX (VALUE)
        for key in ("articleType", "postDate", "nodeID", "magazineIssue")
      ) as pvt
      -- STEP 3b: Group By Event Parameters so that instead of Dataset being per event, it can have the total page views per day per node ID per channel grouping per magazine issue
      GROUP BY nodeID, DATE,magazineIssue, CHANNEL, postDate, articleType 
      HAVING DATE >= DATE("2023-12-01")
      -- Dataset 3 End

      )
) 
  WHERE DIMENSION_12 != "(not set)" AND DIMENSION_12 != "" AND DIMENSION_12 != "2020-01%E2%80%9314" #Removing pages with problematic post dates
  AND PARSE_DATE("%F", regexp_replace(DIMENSION_12, "–", "-")) <= DATE #only including rows that are from the post date onward (NO STAGING DATA)
  AND DATE_DIFF(DATE, PARSE_DATE("%F", regexp_replace(DIMENSION_12, "–", "-")), DAY) <= 14 #Only including rows up to 14 days after the post date since that is all we need
)
-- Finally doing the pivoting of the data!
SELECT *
FROM (SELECT DIMENSION_11, CHANNEL_GROUPING, DIMENSION_4, PAGEVIEWS, x_day FROM table_main) #Grab all data necessary to pivot the data set
PIVOT ( #Doing Said Pivoting
    SUM (PAGEVIEWS) 
    FOR x_day IN (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14)
  ) as pvt
  -- Adding in Identifying Data that is needed to filter in Looker Studio. Join using the Node ID.
JOIN (SELECT DISTINCT DATASOURCE, DIMENSION_11,  PARSE_DATE("%F", regexp_replace(DIMENSION_12, "–", "-")) as DIMENSION_12, DIMENSION_3, monthgroup FROM table_main) using (DIMENSION_11)