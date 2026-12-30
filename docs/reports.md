# Reports

Every report reads `gold_feedback_detail` or `gold_feedback_pain_points` and starts with a date range:

```sql
DECLARE from_date DATE DEFAULT '2026-01-01';
DECLARE to_date   DATE DEFAULT '2026-09-30';
```

Weekly, monthly or daily views are a `DATE_TRUNC` in the query, not a separate table. The screenshots below come from the demo dashboard on synthetic data.

## 1. CES overall and by journey

`sql/30_reports/01_ces_by_journey.sql`: responses, CES and the agree / neutral / disagree split per journey, with an "All journeys" total row (`ROLLUP`).

**Read it as:** journeys below the overall line are where customers work hardest. In the demo, *Raise a complaint* and *Manage home internet* are the hardest; *Recharge* and *Pay bill* the easiest.

## 2. CES trend

`sql/30_reports/02_ces_trend.sql`: CES and % difficult per week and journey. Change `WEEK(MONDAY)` to `MONTH` or `DAY`.

**Read it as:** a sudden drop points to a release, an outage or a policy change. The demo has a planted payment-gateway incident in May–June: the weekly CES falls and recovers in July.

![Effort by journey and weekly trend](images/dashboard_overview.png)

## 3. Why it was difficult (dropdown reasons)

`sql/30_reports/03_low_score_reasons.sql`: for scores 1–2, the share of each clean reason (`ref_reason_map`) within each journey.

**Read it as:** this is the main "why", because every difficult response has a reason, while only some write a comment. *Other (see comment)* is where the open text starts, which is what the pain points explain.

![Why it was difficult](images/dashboard_why_difficult.png)

## 4. Top pain points

`sql/30_reports/04_top_pain_points.sql`: comments per pain point (distinct responses, since one comment can name several problems), share of all comments, average CES and churn-risk comments.

## 5. Pain point × journey

`sql/30_reports/05_pain_point_by_journey.sql`: feeds a heatmap showing where each problem appears. A problem concentrated in one journey has one owner; one spread across all journeys (such as reaching support) is a cross-cutting issue.

![Pain points](images/dashboard_pain_points.png)

## 6. Comment drill-down

`sql/30_reports/06_comment_drilldown.sql`: the comments behind one pain point, in English, with score, sentiment, intent, platform and app version. Arabic comments keep the original next to the translation, and personal data is already masked.

![Read the comments](images/dashboard_comments.png)

## 7. CES by platform, app version and customer type

`sql/30_reports/07_ces_by_platform_and_customer.sql`: groups with at least 30 responses, lowest CES first. It's useful after an app release.

## 8. Monthly new-theme review

`sql/30_reports/08_new_theme_review.sql`: problems Gemini named that matched no approved pain point, with example comments. A theme that keeps growing goes into the next taxonomy version.
