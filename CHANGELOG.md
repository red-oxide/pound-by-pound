<!--
SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
SPDX-License-Identifier: MPL-2.0
-->

# Changelog

All notable changes to Pound by Pound. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions are
[calendar versions](https://calver.org/), `YY.MINOR.PATCH`: the year of the
release, then a count of that year's releases and a count of fixes to each, both
starting at 0 (26.0.0, then 26.0.1 for a fix, 26.1.0, and 27.0.0 in January).

## [Unreleased]

- First version: reads weigh-ins (weight, body fat %, lean body mass and BMI)
  from Apple Health, including a smart scale syncing through its app, and saves
  manual entries there.
- Trend weight, percentage milestones (of the way to the goal or of body
  weight), a forecast date for each milestone and the goal, and an optional
  target date with the pace it needs.
- Charts for weight, body fat, lean mass and BMI, and the fat and lean split of
  the change since the start.
- Milestone notifications, and home screen and lock screen widgets.
- Settings for what progress goes by (trend weight or scale reading), how the
  trend smooths (light, medium, heavy or a 7-day average) and the forecast's
  shape (straight line, weighted line, slowing or curve), with a likely date
  range for each milestone.
- An About screen (version, privacy policy, source code, license) and ways
  to report a problem or suggest a feature, with the app version and device
  filled in.
- Try the app with sample data: five months of made-up weigh-ins and a goal,
  kept apart from Apple Health and your own goal.
- Clearer empty states: what to check when no weigh-ins show up, and a note
  when the last weigh-in is two weeks old or more.
- A health disclaimer, and warnings when a target date needs more than 2 lb (or
  1% of body weight) a week or the goal weight is below a healthy BMI.
- A celebration with confetti when a milestone is reached, and a card to share
  it that shows how far you've come but not your weight. Tap any reached
  milestone to share it later.
- Larger text and VoiceOver: the big number grows with text size, cards stack
  at the largest sizes, and the chart has a spoken summary.
- Percent of body weight lost (or gained) since the start, shown on Today, the
  milestones, the chart's touch details, History, the share card and the
  widgets, whatever the milestones count by.
- The forecast shows when you're expected to move into each BMI category on
  the way to your goal.
- Export from History or Settings: a PDF report (summary and forecast,
  milestones, charts with trend and goal lines, a table of weigh-ins) and/or a
  CSV spreadsheet, for any date range and with the columns you pick. Email it
  to yourself or share and save it anywhere.
- Dark and tinted app icons for iOS 18 Home Screens.
- Your goal and settings sync through iCloud, so they come back on a new phone
  or after reinstalling. Weigh-ins stay in Apple Health as before.
- An optional weigh-in reminder, only on days you haven't weighed in yet, and
  an optional weekly summary of your week's change, body weight change and next
  milestone.
- A "Holding steady" note on Today when the trend has been flat for three weeks
  or more.
- Shortcuts and Siri: "Log my weight in Pound by Pound" and "How far to my goal
  in Pound by Pound", also in Spotlight and the Shortcuts app.
- Past goals: clearing a goal or starting a new one keeps the old one, with its
  result, change, body weight percent and the dates each milestone was reached.
- Pregnancy tracking: enter a due date and your weight before pregnancy, and
  Today, the widgets and the weekly summary show the week, the gain so far and
  the recommended range for that stage (US Institute of Medicine 2009
  guidelines, by pre-pregnancy BMI, including twins). Your goal pauses until it
  ends. Past pregnancies are kept, shaded on the chart with their recommended
  band, marked in History, and exportable as a column, so pregnancy weight is
  told apart from other changes. You can also add a past pregnancy.
- Bulk mode: a goal type for gaining muscle, at a recommended pace of 0.25–0.5%
  of body weight a week for newer lifters or up to 0.25% for experienced ones
  (Iraki et al. 2019). Today shows your four-week pace against it and how the
  gain splits between lean mass and fat, the chart shades the recommended
  pace, and the goal editor warns when a target date needs a faster bulk.
- Pinch to zoom the Trends chart, from a week to everything; Back to today
  resets it.
- Forecast lines on the body fat, lean mass and BMI charts too. Body fat and lean
  mass are forecast from their own readings with the same settings as weight;
  BMI follows the weight forecast.
