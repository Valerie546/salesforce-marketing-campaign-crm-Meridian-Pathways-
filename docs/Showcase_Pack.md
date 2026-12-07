# Meridian Pathways: Showcase Pack

Portfolio case study, demo script and talking points for the enquiry capture and campaign attribution build. Everything below is limited to what was executed in the org. Items not verified are marked.

## 1. The brief (client story)

Meridian Pathways is a fictional immigration and visa consultancy. Enquiries arrived by email, phone and an unstructured web form. Nobody could say which campaign produced a client, duplicates wasted consultant time, consent was not recorded, and a bad submission could vanish without a trace.

**Goal:** one governed intake path from landing page to consultant, with attribution, consent, deduplication, routing and reporting, built on the Salesforce platform the client already owns, with Marketing Cloud treated as a later phase.

## 2. What was built

| Layer | Component | Purpose |
|---|---|---|
| Data | `Marketing_Enquiry__c`, `Enquiry_Failure__c`, Contact fields | One record per submission, consent evidence, failure log with a replay payload |
| Capture | Visualforce page `EnquiryLanding` on a public Site | Accessible responsive form, consent tick-boxes, honeypot, UTM capture |
| Processing | Apex `EnquirySubmissionService` | Validate, match Contact by lower-cased email, create Lead if unmatched, flag duplicates, link Campaign, never overwrite original source |
| Routing | Flow `ENQ_Route_Owner` | Assign regional queue by destination, fallback to General Triage |
| Alerting | Flow `ENQ_Staff_Alert` plus custom label `ENQ_Desk_Email` | Email the desk on each genuine enquiry; the address is configuration, not hard-coded in the Flows |
| Hygiene | Flow `ENQ_Stale_Check` (scheduled daily) | Flag enquiries untouched for 2 days as Needs Review |
| Follow-up | Flow `ENQ_Followup_Task` | Task for the owner, due in 2 days, when an enquiry is Qualified |
| Operations | Flow `ENQ_Failure_Alert` | Emails the admin whenever a failure is logged |
| Customer comms | Native HTML acknowledgement (`EnquiryEmailBuilder`) | Branded confirmation with reference number |
| Workspace | Lightning app "Meridian Enquiry Desk" | One branded app with the enquiry, lead, contact, campaign, task, report and dashboard tabs |
| Insight | 8 reports, 1 dashboard | Source, destination, service, new vs existing, pipeline, trend, duplicates, needs review |
| Access | Permission sets `ENQ_Agent`, `ENQ_Admin`, 4 queues, 5 demo users | Least privilege; guest user gets the page and three Apex classes only |
| Case journey | Opportunity stages Agreement Signed to Decision Pending, Closed Lost reason rule, stage tasks, consultation date rule, client emails on consultation, enquiry end and case close | Every path ends with a defined outcome and the client is told |
| Complaints | Case fields, queue `ENQ Complaints`, 4 flows (intake, acknowledge, escalate, close), `ENQ_Complaints` permission set, public Visualforce form posting to Web-to-Case, complaints report | Staff and public intake, two-day response target, escalation, outcome required to close |
| Marketing Cloud | Blueprint only | Journey and data-extension mapping, nothing implemented |

## 3. Design decisions worth explaining

1. **Never silently discard.** Spam is stored and flagged, a same-day repeat is merged into the original and counted, a later-day repeat is a new linked enquiry, unexpected failures are logged with the payload so they can be replayed.
2. **Database-enforced duplicate key** (lower(email)|destination|service|day) instead of query-then-insert, so concurrent submissions cannot create twins.
3. **Idempotent submissions** through a per-page-load token, so a double click or retry returns the same reference.
4. **Server-side truth.** Consent, timestamps and attribution are stamped in Apex. The browser is never trusted.
5. **Declarative first, code where needed.** Routing, alerting and stale checks are Flows. Apex is used only for the guest-facing transactional write path, where Flows cannot give atomic matching, race-safe dedupe and rollback.
6. **Original campaign source is write-once**, so reporting stays honest when a person responds to several campaigns.
7. **Roles follow licences.** Sales (Sales Consultant A, Sales Consultant B (admin)) and service (Service Agent) are on full Salesforce licences because the Platform licence cannot reach Lead, Opportunity or Case. Permission sets `ENQ Sales`, `ENQ Service` and `ENQ Complaints` carry the role, so access is explained by role and not by accident of profile.
8. **A repeat is information.** The same person asking again on the same day is noise and is merged; asking again on a later day is renewed interest and is a new enquiry linked to the first.
9. **Qualified creates the visa case.** A flow creates the Opportunity at Qualified, links it back to the enquiry and adds the primary contact role when there is a Contact.
7. **Honest scope.** Marketing Cloud is a blueprint, not a claimed build.

## 4. Evidence (executed)

- Apex: 13 tests, 0 failures (re-run 6 Dec after the duplicate-merge change). `EnquirySubmissionService` 136 of 148 lines (about 92%), `EnquiryEmailBuilder` 8 of 8.
- Testing found a real bug: the closure-reason rule blocked every honeypot submission. Fixed and covered by the honeypot test.
- Opportunity flow executed with a temporary enquiry with and without a Contact; records deleted afterwards.
- Web-to-Case complaint form: one live public submission created a Case routed to the ENQ Complaints queue (then deleted). The complaint acknowledgement and consultation-booked emails were received in an inbox.
- Live: two submissions through the public Site (ENQ-00029, ENQ-00031) created records, routed to ENQ Europe and stamped the acknowledgement.
- Stale check: executed manually on 4 Dec (ENQ-00015 flagged, recent record untouched) and then ran on schedule on 5 Dec at 02:05 UTC with no new failures.
- Reports: all 8 run with organization scope. Destination, Service and New vs Existing each total 14 non-duplicate enquiries, which matches 15 records minus 1 duplicate.
- Follow-up task: setting ENQ-00022 to Qualified created a Task for its owner due 2 days later (checked by query).
- A real failure was observed and handled: the Developer Edition 15-email daily limit was hit (FAIL-0001). The enquiry was saved and the failure logged.

## 5. Known limits (say these in the interview)

- Complaint form: one live submission created a correctly routed Case (then deleted). Escalation, bell notifications and Email-to-Case are untested or not built.
- Platform-licence users (Unassigned User 1, Unassigned User 2, Unassigned User 3) are outside the process because their licence cannot open Leads, Opportunities or Cases. Only two sales users cover the regional queues.
- Same-day duplicate merge uses the server date (UTC), so it is not tested across a real midnight boundary.
- Email arrival is confirmed only for the complaint acknowledgement and the consultation-booked email. The case-closed, complaint-closure and Closed Lost emails are built but not yet received in an inbox.
- The failure-alert Flow is built and active but has not been triggered, so its email is untested.
- Not tested: phone-width layout, keyboard and screen-reader behaviour, guest-user read denial, 200-record bulk, forced fault paths in the Flows.
- Developer Edition caps single emails at 15 per day, so this is a demo, not a load test.
- Lead conversion, retention and erasure processes are not built.

## 6. Five-minute demo script

1. **Story (30s):** the problem in section 1.
2. **Landing page (60s):** open the public Site, show consent boxes and validation by submitting with a bad email, then submit a valid enquiry with a UTM link.
3. **Result (60s):** open the new enquiry. Point to reference, consent evidence, campaign source, match method, queue owner, acknowledgement time.
4. **Safety (60s):** show ENQ-00024 (duplicate, linked to the original) and the Needs Review enquiry ENQ-00015.
5. **Insight (60s):** open the dashboard, then the Source and Destination reports.
6. **Close (30s):** the architecture decisions in section 3 and the Marketing Cloud blueprint as phase two.

## 7. Résumé and profile bullets

- Designed and built an end-to-end enquiry capture and attribution solution on Salesforce for a visa consultancy: public landing page, race-safe deduplication, consent capture, queue routing, branded acknowledgement, and an 8-report dashboard.
- Chose a Flow-first architecture, using Apex only for the guest-facing transactional intake, and verified it with 12 passing Apex tests (about 91% service coverage) and live end-to-end submissions.
- Built failure handling that never drops a submission: spam and duplicates are stored and flagged, and unexpected errors are logged with a replay payload.
- Documented the design, test evidence, limits and a Marketing Cloud mapping as a hand-over pack.

## 8. Suggested screenshots for the portfolio

Landing page (desktop and phone), an enquiry record, the dashboard, the Flow canvas for `ENQ_Route_Owner`, the Apex test results, and the Test Plan sheet.
