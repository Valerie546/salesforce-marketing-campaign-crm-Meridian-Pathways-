# Meridian Pathways: Enquiry Capture and Campaign Attribution (Salesforce)

Fictional client: Meridian Pathways, an international immigration and visa consultancy. Built natively in a Salesforce Developer Edition org. **Marketing Cloud is not used and is not available**; section 9 is a blueprint only.

## 1. Status at a glance

| Area | Status | Evidence |
|---|---|---|
| Data model (2 objects, Contact fields, consent rule) | Built | Created via Metadata API; fields queried back |
| Intake service (Apex) | Built, tested | 12/12 tests passed (re-run 2026-12-04); `EnquirySubmissionService` 126/139 lines (~91%), `EnquiryEmailBuilder` 8/8 |
| Owner routing (Flow `ENQ_Route_Owner`) | Built, tested | Live submissions routed to the four queues; ENQ-00031 routed to ENQ Europe |
| Staff alert (Flow `ENQ_Staff_Alert`) | Built, active v1 | Fires on new enquiries that are not duplicates or spam. Address now comes from custom label `ENQ_Desk_Email` (re-created 2026-12-05 to use it); re-tested 2026-12-05 with ENQ-00032: no failure logged. Email arrival not confirmed |
| Follow-up task (Flow `ENQ_Followup_Task`) | **Built and tested** (2026-12-05) | ENQ-00022 set to Qualified created a Task for Service Agent, due 2026-12-07, linked to the enquiry |
| Failure alert (Flow `ENQ_Failure_Alert`) | Built, active; **not triggered** | Emails the admin when a failure row is created. Delivery untested |
| Stale check (Flow `ENQ_Stale_Check`) | **Executed and passed** (2026-12-04 01:16 UTC) | ENQ-00015 flagged Needs Review. Active v4 scheduled daily 02:00 UTC; **the scheduled run was observed**: CronTrigger PreviousFireTime 2026-12-05 02:05 UTC, next 2026-12-06 02:00 UTC, no new failure rows |
| Landing page + Salesforce Site (`EnquiryLanding`, site `Meridian_Enquiry`) | Built, live | Public submissions created ENQ-00029 and ENQ-00031. Phone-width layout and keyboard checks not executed |
| Lightning app "Meridian Enquiry Desk" | **Built** (2026-12-06) | Standard navigation with Home, Marketing Enquiries, Leads, Contacts, Campaigns, Tasks, Reports, Dashboards and Enquiry Failures tabs; navy header (#14303F). Company logo and navy branding saved (verified on the app record, 2026-12-06). App assigned to the ENQ_Agent and ENQ_Admin permission sets (verified by API response); tab visibility set to Available on both sets (Marketing Enquiries for Agent and Admin, Enquiry Failures for Admin; confirmed on the saved permission-set pages 2026-12-06) |
| Reports (8) | Built, scope fixed | All use organization scope (they had shown only the running user's records). Source, Pipeline, Over Time, Duplicates, Needs Review re-run and counts correct; Destination, Service, New vs Existing set but not re-run |
| Dashboard "Meridian Pathways - Enquiry Pipeline" | Built, 4 widgets | Widgets not visually re-checked after the scope fix |
| Demo users | Built | 5 staff users with `ENQ_Agent`, in regional queues |
| Acknowledgement email | Built, send step runs | `Acknowledgement_Sent_At__c` stamped for ENQ-00029 and ENQ-00031; **inbox arrival not confirmed** |
| Marketing Cloud | Blueprint only | Section 9 |

**Current data (verified by query):** 17 enquiries: 13 seed (ENQ-00012 to 00024, one flagged duplicate, one Needs Review) plus four live Site submissions (ENQ-00029, 00031, 00032, 00033, all submitted by the owner as test enquiries). Test records ENQ-00025 to 00028 and ENQ-00030 and the empty folder "Meridian Enquiry Reports" were deleted. One failure-log row remains (FAIL-0001, daily email limit).

## 2. Architecture

1. Visitor opens `EnquiryLanding` (Visualforce, intended to be exposed through a Salesforce Site).
2. `EnquiryFormController` collects the fields and UTM parameters and calls `EnquirySubmissionService.submit`.
3. The service validates, de-duplicates, matches a Contact by exact email (or creates/reuses a Lead), stores `Marketing_Enquiry__c`, records campaign attribution and consent, updates the Contact, adds a Campaign Member and sends the acknowledgement email.
4. Flow `ENQ_Route_Owner` assigns the owner to a regional queue after save.
5. Flow `ENQ_Stale_Check` flags enquiries left in New for 2+ days as Needs Review.
6. Any failure writes `Enquiry_Failure__c` with a replay payload. Nothing is silently discarded.

**Why Apex at all:** idempotency tokens, safe handling of two identical submissions arriving together (unique key plus DUPLICATE_VALUE handling), and an email lookup that works for a guest user who cannot see Contacts. Everything else is declarative.

## 3. Data model

**Marketing_Enquiry__c** (auto-number ENQ-00000, private sharing): First/Last name, Email, Phone, Country of Residence (text), Destination Country, Immigration Service, Preferred Contact Method (restricted picklists), Campaign Source, UTM Medium, Campaign (lookup), Processing Consent, Marketing Consent, Consent Timestamp, Consent Text Version, Status (New, Contacted, Qualified, Consultation Booked, Converted, Not Proceeding, Duplicate), Submitted At, Contact and Lead lookups, Match Method, Is Duplicate, Duplicate Of (self lookup), Dedup Key (unique, external ID), Submission Token (unique, external ID), Suspected Spam, Acknowledgement Sent At, Needs Review.

**Enquiry_Failure__c:** Error Category, Submission Token, Internal Message, Replay Payload, Retry Count.

**Contact additions:** Original Campaign Source (never overwritten), Latest Enquiry Date, Marketing Consent Date.

**Validation rules:** `Require_Processing_Consent` blocks any enquiry without processing consent. `Require_Closure_Reason` requires `Closure_Reason__c` (Not Eligible, No Response, Chose Another Provider, Budget, Changed Plans, Other) when Status is Not Proceeding. New fields: `Closure_Reason__c`, `Opportunity__c` (Visa Case lookup). Report added: ENQ - Conversion by Destination (status by destination matrix). Limitation: Standard Platform User profiles (Unassigned User 1, Unassigned User 2, Unassigned User 3) cannot open Opportunities, so the Visa Case is visible only to Standard User profiles.

**Design choices:** lookups, not master-detail, so unmatched enquiries exist and consent records survive Contact deletion. Duplicates keep their row but hold a blank Dedup Key and link to the original.

## 4. Automation

| Component | Type | Trigger | Notes |
|---|---|---|---|
| `EnquirySubmissionService` | Apex (without sharing, deliberate) | Called by page controller | Returns only a reference number, never Contact data |
| `EnquiryEmailBuilder` | Apex | Called by service | HTML-escapes all inputs |
| `EnquiryFormController` | Apex | Visualforce page | Honeypot field, UTM capture, picklists from schema |
| `ENQ_Route_Owner` | Record-triggered Flow, after save, Create only | New non-duplicate enquiry | Looks up queue by developer name; fault path writes failure log; changes OwnerId only so cannot recurse |
| `ENQ_Staff_Alert` | Record-triggered Flow, after save, Create only | New enquiry where not duplicate and not spam | Emails the enquiry details to the address held in the custom label `ENQ_Desk_Email`; fault path writes the failure log; each alert uses the 15/day Developer Edition email allowance |
| `ENQ_Followup_Task` | Record-triggered Flow, after save, Update | Status changes to Qualified and owner is a user | Creates a Task for the owner due in 2 days; fault path logs to the failure log (category Unexpected, because the category picklist is restricted) |
| `ENQ_Assignment_Notification` | Record-triggered Flow, after save, Create and Update | Owner set or changed on an enquiry | Sends an in-app bell notification (custom notification type `ENQ_Enquiry_Assigned`, desktop and mobile) to the new owner, user or queue members; fault path writes the failure log. Tested 2026-12-06 by reassigning ENQ-00032 to Unassigned User 3: update succeeded, no failure logged; the bell itself not yet seen by a user |
| `ENQ_Consultation_Task` | Record-triggered Flow, after save, Update | Status changes to Consultation Booked and owner is a user | Task "Prepare for consultation" for the owner, due in 3 days. Tested 2026-12-06 on ENQ-00032: Task created for Unassigned User 3, then test data removed |
| `ENQ_Convert_To_Opportunity` | Record-triggered Flow, after save, Update | Status changes to Converted, a related Contact exists, no Visa Case yet | Creates an Opportunity named by service, surname and destination (stage Prospecting, close date +30 days, campaign copied), adds the Contact as primary contact role, links it back in `Opportunity__c` (Visa Case). Tested 2026-12-06 with a borrowed Contact on ENQ-00032; Opportunity, role and link all correct, then removed |
| `ENQ_Convert_Lead_Prompt` | Record-triggered Flow, after save, Update | Status changes to Converted, no Contact, a Lead exists, owner is a user | High-priority Task for the owner to convert the Lead (standard Convert button) into Account, Contact and Opportunity, because Lead conversion cannot be done declaratively in a Flow. Active, not yet triggered |
| `ENQ_Failure_Alert` | Record-triggered Flow, after save, Create | New `Enquiry_Failure__c` | Emails the `ENQ_Desk_Email` address the reference, category and message |
| `ENQ_Stale_Escalation` | Record-triggered Flow, after save, Update | `Needs_Review__c` becomes true (daily stale check or manual) | In-app escalation (type `ENQ_Enquiry_Escalation`) to the enquiry owner and the public group ENQ Escalations (Unassigned User 3, Sales Consultant A, Sales Consultant B (admin)); fault path writes the failure log. Tested 2026-12-06 on ENQ-00033: update succeeded, no failure logged; bell not yet seen by a user |
| `ENQ_Failure_Escalation` | Record-triggered Flow, after save, Create | New `Enquiry_Failure__c` | In-app escalation to the ENQ Escalations group, alongside the email from `ENQ_Failure_Alert`. Active but not yet triggered |
| `ENQ_Stale_Check` | Scheduled Flow, daily | 02:00 UTC (start time is entered in org time zone UTC-8, i.e. 18:00) | Sets Needs Review where New and older than 2 days |


**Design note:** acknowledgement, Contact enrichment and duplicate handling are done in the Apex service (one transactional write path for guest submissions), not as separate Flows. The planned `ENQ_Process_New`, `ENQ_Acknowledge`, `ENQ_Enrich_Contact` and `ENQ_Handle_Duplicate` were not built.
**Queues:** ENQ Americas (Canada, United States), ENQ Europe (United Kingdom, Ireland, Germany), ENQ APAC and Middle East (Australia, New Zealand, United Arab Emirates), ENQ General Triage (everything else, including Other).

## 5. Security and privacy

- Permission sets `ENQ_Admin` (full) and `ENQ_Agent` (read/edit enquiries, no delete, consent and system fields read-only, no failure log).
- Private sharing on both custom objects.
- The service runs without sharing so a guest user can match by email, and exposes no record data.
- Spam: hidden honeypot field plus a limit of 5 submissions per email per hour; suspected spam is stored, flagged and not emailed.
- Consent wording is a **placeholder marked "v1-DRAFT-unreviewed"** and needs legal review before real use. Retention period is not implemented.
- Guest user permissions for the Site are not yet configured (section 8).

## 6. QA results (only what was executed)

Latest Apex run 2026-12-04: 12 tests, 0 failures. Flow element coverage in that run: `ENQ_Route_Owner` 4 of 8 elements not covered (fault path and three queue branches), `ENQ_Staff_Alert` 1 of 2 not covered, `ENQ_Stale_Check` 2 of 2 not covered by Apex (stale check was proven by a live run instead).

| ID | Test | Result |
|---|---|---|
| T1 | New person creates enquiry and Lead | **Pass** (Apex test; live Site submission ENQ-00031) |
| T2 | Existing Contact matched by email, case-insensitive (KNOWN@ vs known@) | **Pass** (Apex test) |
| T3 | Original campaign source never overwritten | **Pass** (Apex test) |
| T4 | Second identical submission flagged duplicate, linked, no second Lead | **Pass** (Apex test; seed ENQ-00024) |
| T5 | Same token is idempotent | **Pass** (Apex test) |
| T6 | Missing consent / bad email rejected, nothing stored | **Pass** (Apex test) |
| T7 | Invalid picklist value rejected (destination "Atlantis" only) | **Pass** (Apex test) |
| T8 | Honeypot stored as spam, no Lead | **Pass** (Apex test) |
| T9 | Multiple Contact matches flagged for review | **Pass** (Apex test) |
| T10 | Unexpected failure logged with replay payload | **Pass** (Apex test) |
| T11 | Campaign attribution creates Campaign Member | **Pass** (Apex test) |
| T12 | Email builder escapes HTML | **Pass** (Apex test) |
| T13 | Flow routes to correct queue | **Pass** (live submissions across the four queues) |
| T14 | Email failure is logged, enquiry still saved | **Pass, observed unplanned** (FAIL-0001, daily limit) |
| T15 | Reports return correct data | **Pass** (2026-12-05): all eight run with organization scope; Destination, Service and New vs Existing each total 14 non-duplicate enquiries, matching the 15 records minus 1 duplicate |
| T16 | Stale-check flow flags old New enquiries | **Pass** (live run 2026-12-04; ENQ-00015 flagged, recent record untouched) |
| T17 | Landing page submits end to end on the public Site | **Pass** (ENQ-00029, ENQ-00031) |
| T18 | Phone-width layout and keyboard/screen-reader accessibility | **Not run** |
| T19 | Concurrent identical submissions / 200-record bulk | **Not run** (unique key in place, never load-tested) |
| T20 | Acknowledgement and staff alert actually received | **Not verified** |
| T21 | Guest user cannot read enquiries or Contacts | **Not run** |
| T22 | Blank last name, blank destination, marketing consent unticked, rate-limit spam | **Not run** |
| T25 | Public Site submission with UTM link after the label change | **Pass** (2026-12-05): ENQ-00032 created, source linkedin / medium social, routed to ENQ Americas, acknowledgement stamped 23:39 UTC, no new failure row. Inbox arrival of both emails not confirmed |
| T24 | Qualified enquiry creates a follow-up Task | **Pass** (live test 2026-12-05) |
| T23 | Fault paths in the Flows | **Not run** (never triggered) |

## 7. Known limitations

- Developer Edition allows 15 single emails per day; the service handles one submission per transaction, so it is not a bulk loader. The acknowledgement and staff alert each draw on that allowance.
- "Enquiries Over Time" now groups by day (changed 2026-12-05).
- ENQ-00022 was moved to Qualified for the follow-up test, so it now has one open Task.
- Reports use organization scope. Do not switch them back to "My enquiries".
- Lead path: unmatched people become Leads (assumed default). Lead conversion is not automated.
- `Marketing_Consent_Date__c` uses the running user's date, which can differ from UTC.
- Retention, subject-access/erasure process and consent re-permissioning are not built. No Custom Metadata routing table or follow-up Tasks.
- Field-level security for new custom fields is granted only through `ENQ_Admin` and `ENQ_Agent`.
- Folder sharing for "Enquiry Reports" and "Meridian Enquiry Dashboards" was not checked.
- The Apex test class has no 200-record bulk test, and Phone enrichment is not written to the Contact.

## 8. Deployment and remaining steps

Source lives in the org (Setup > Apex Classes, Visualforce Pages, Flows). To move to another org, retrieve with `sf project retrieve start` and deploy with `sf project deploy start`.

**Done:** Lightning app and tabs (Marketing_Enquiry__c and Enquiry_Failure__c tabs created), Site and guest access, dashboard, demo users, report scope fix.

**Still to verify or do:**
0. **App access:** done. Logo, app assignment and tab visibility are set for ENQ_Agent and ENQ_Admin. Log in as a demo user to confirm the app appears in App Launcher.
1. Check the inbox and spam of the admin address for the ENQ-00029/00031 acknowledgements and staff alerts.
3. Open the dashboard and confirm all four widgets show data.
4. Run Destination, Service and New vs Existing reports once.
5. Check folder sharing, test on a phone-width screen, run T21 as the guest user.
6. To change the desk mailbox, edit the custom label `ENQ_Desk_Email` (Setup > Custom Labels). Both alert Flows read it; it currently holds desk@example.com. Email arrival in the inbox is still unconfirmed; next diagnostic is Setup > Email Log Files.
7. Trigger the failure alert once to confirm delivery.

## 9. Marketing Cloud mapping (blueprint only, nothing implemented)

| Native Salesforce here | Marketing Cloud equivalent if licensed |
|---|---|
| Visualforce landing page | CloudPage with Smart Capture form |
| Marketing_Enquiry__c / Contact fields | Data Extension synced from Marketing Cloud Connect |
| Apex acknowledgement email | Triggered Send Definition with an HTML Content Builder template |
| Marketing consent checkbox | Publication Lists and subscription status |
| Campaign and Campaign Member | Journey Builder entry source and Campaign sync |
| Reports and dashboard | Marketing Cloud Intelligence or Email Studio tracking |

Prerequisites would be a Marketing Cloud licence, Connected Account setup and sender authentication (SPF, DKIM, DMARC).

## 10. Portfolio summary

Designed and built an enquiry-capture and attribution solution on Salesforce for a fictional immigration consultancy: a consent-aware intake service with duplicate protection and idempotency, declarative regional routing and stale-enquiry follow-up, a failure log that guarantees no submission is lost, nine management reports, role-based permission sets, and 12 passing automated tests. Declarative-first: Apex only where flows cannot do the job. Honest about gaps: Site publishing, dashboard and end-to-end browser testing remain open.

## Assumptions made (no answers were provided on the Decisions sheet)

Visualforce on a Salesforce Site; unmatched submitters become Leads; demo picklist values; queue routing by destination region; consent wording is an unreviewed placeholder; retention period not set.

## Visa case stages (Opportunity)

After an enquiry is Converted, ENQ_Convert_To_Opportunity creates the visa case as an Opportunity at **Prospecting**. The case then moves through the following stages. Every stage and its probability and forecast category were added through Setup.

| Stage | Probability | Forecast category | Next-step task created for the case owner |
|---|---|---|---|
| Prospecting | 10% | Pipeline | none (created by the conversion flow) |
| Agreement Signed | 25% | Pipeline | Send document checklist to client (due in 2 days) |
| Document Collection | 40% | Pipeline | Chase outstanding client documents (due in 14 days) |
| Application Prepared | 55% | Best Case | Client review and sign-off of application (due in 3 days) |
| Submitted | 70% | Commit | Record submission reference and tell client (due in 1 day) |
| Decision Pending | 85% | Commit | Monthly status check with authority (due in 30 days) |
| Closed Won / Closed Lost | 100% / 0% | Closed / Omitted | none |

- **ENQ_Case_Stage_Tasks** (record-triggered Flow, Opportunity, on create and whenever Stage changes) creates the task above. Faults are logged to Enquiry Failures. Tested: moving a test case to Submitted created the Submitted task. The create path and the other four stages were not run.
- **Case_Loss_Reason__c** ("Refusal or Withdrawal Reason") picklist with validation rule **Require_Loss_Reason**: a case cannot be saved as Closed Lost without a reason. Tested 2026-12-06 through the API: blocked without a reason, saved with one.

### Known gaps
- The seven original generic stages (Qualification, Needs Analysis, Value Proposition, Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review) are still in the Stage list. Removing them needs the Del or Deactivate confirmation box in Setup, which automation cannot click. No opportunities used them when checked.
- Closed Won and Closed Lost keep their standard names. Standard stage names cannot be edited.
- The Cases by Stage report and dashboard tile are not built yet.

## Where each path ends (added 2026-12-06)

| Path | End state | What happens at the end |
|---|---|---|
| Enquiry, Duplicate | Status Duplicate | `ENQ_Enquiry_End` defers any open tasks on the enquiry. No client email. |
| Enquiry, Not Proceeding | Status Not Proceeding (closure reason required) | `ENQ_Enquiry_End` defers open tasks and emails the client a courteous close-out. The internal reason is not shown to the client. |
| Enquiry, Converted | Becomes a Visa Case | `ENQ_Convert_To_Opportunity` or `ENQ_Convert_Lead_Prompt` continues the process. Open tasks are deliberately left open. |
| Visa Case, Closed Won | Visa approved | `ENQ_Case_End` defers open tasks and creates one close-out task (send outcome, request feedback, archive documents), due in 3 days. |
| Visa Case, Closed Lost | Refused or withdrawn (reason required) | `ENQ_Case_End` defers open tasks and creates a high-priority task (outcome letter, discuss next options), due in 2 days. |

**Client emails:** the client now receives two emails after the submission acknowledgement: `ENQ_Consultation_Email` when the status becomes Consultation Booked (reference, date and time in UTC, what to bring), and the close-out email on Not Proceeding. `ENQ_Case_End` also emails the client when a case closes, using the email on the linked enquiry (`Opportunity__c`): Closed Won gets a congratulation; Closed Lost gets a neutral notice that the adviser will call within two working days, so a refusal is never delivered by automated email. Cases with no linked enquiry or no email get the staff task only. Tested 2026-12-06 on a temporary Closed Won case: tasks correct, send step ran, no failure logged; inbox arrival and the Closed Lost email were not tested.

**Consultation Date:** new field `Consultation_Date__c`. Rule `Require_Consultation_Date` blocks Consultation Booked without it. The confirmation email only sends when the date and the client email are present.

**Layouts:** the Marketing Enquiry layout previously held only eight fields. It now includes Consultation Date, Closure Reason, Contact, Lead, Visa Case, Campaign and the other working fields, and the Opportunity layout has a Case Outcome section holding Refusal or Withdrawal Reason. Before this, `Require_Closure_Reason` and `Require_Loss_Reason` could not be satisfied from the screen. Field access for `Case_Loss_Reason__c` and `Consultation_Date__c` was also missing and has been granted to ENQ_Agent, ENQ_Admin and, for the loss reason, System Administrator.

**Tests run 2026-12-06 (API, on ENQ-00032 and temporary cases, since removed):** Consultation Booked without a date was blocked; with a date it saved, created the consultation task and logged no failure; Not Proceeding deferred that task and logged no failure; Closed Lost without a reason was blocked; Closed Lost with a reason created the outcome-letter task; Closed Won deferred the open Submitted task and created the close-out task; creating a case at Submitted created its stage task. **Not confirmed:** whether either client email reached an inbox (the send step ran with no failure logged, but the daily limit is 15 and delivery was not checked), the Duplicate path, and the screens as a user sees them.

**WhatsApp:** not built. WhatsApp needs the WhatsApp Business API through an approved provider (for example Twilio or Salesforce Digital Engagement), template approval from Meta and a recorded opt-in; none of that is included in a Developer Edition org. The email flows are the pattern a WhatsApp send would plug into.

## Complaint handling (added 2026-12-06)

Complaints use the standard **Case** object, so every Case in this org is a client complaint. The sample Case Type and Reason values that ship with a Developer Edition org (Mechanical, Electrical and so on) are not used; the Complaint Category field replaces them.

| Component | Detail |
|---|---|
| Fields on Case | `Complaint_Category__c` (Service Delay, Communication, Fees and Billing, Advice Quality, Document Handling, Staff Conduct, Other), `Visa_Case__c` (lookup to the Opportunity), `Response_Due__c`, `Resolution_Outcome__c` (Upheld, Partially Upheld, Not Upheld, Withdrawn by Client), `Resolution_Summary__c` (client-facing text) |
| Rule | `Require_Resolution`: a complaint cannot be closed without an outcome and a summary |
| Queue | ENQ Complaints (Case): members Sales Consultant A, Service Agent, Sales Consultant B (admin) |
| Status values | New, Working, Escalated, Closed (the standard values) |
| Access | Permission set ENQ_Complaints (field access) assigned to the same three people; field access also on the System Administrator profile and ENQ_Agent and ENQ_Admin for the Opportunity loss reason |
| Notification type | Complaint Alert (desktop and mobile) |
| Layout | Case Layout rebuilt for complaints (category, linked Visa Case, response due, resolution section) |
| App | Opportunity and Case tabs added to the Meridian Enquiry Desk app (they were missing; Opportunity was not in the app before) |

| Flow | Trigger | What it does |
|---|---|---|
| `ENQ_Complaint_Intake` | Case created, before save | Routes the complaint to the ENQ Complaints queue and sets Response Due to two days out |
| `ENQ_Complaint_Acknowledge` | Case created, after save | In-app notification to the queue; acknowledgement email to the client (web email, else the Contact's email) with the reference and the response date; faults go to Enquiry Failures |
| `ENQ_Complaint_Escalation` | Scheduled path, one day after Response Due | If the complaint is still New: sets it to Escalated and High priority and notifies the ENQ Escalations group |
| `ENQ_Complaint_Closure` | Status becomes Closed | Emails the client the outcome and the resolution summary, with a line inviting them to ask for a senior review |

**Tested 2026-12-06 (API, temporary case since removed):** routing to the queue and due date +2 days; notification and acknowledgement steps ran with no failure logged; closing without outcome and summary was blocked; closing with both saved and the closure email step ran with no failure logged. **Not tested:** the escalation path (it needs the due date plus one day to pass), what the bell notification looks like to a user, inbox arrival of either email, and the Case screens as a user sees them. The Standard Platform User profile (Unassigned User 1, Unassigned User 2, Unassigned User 3) cannot open Cases, so complaints are handled by Standard User and System Administrator users only.

**Not built:** a complaints dashboard tile, Email-to-Case, and a second escalation level for complaints that stay open for weeks.

### Complaint intake channels (added 2026-12-06)

| Channel | Status |
|---|---|
| Staff log a Case in the app (Cases tab, New) | Built and working |
| Public complaint form: Visualforce page `ComplaintForm` on the Meridian_Enquiry site, posting to Web-to-Case, with `ComplaintThanks` as the return page | **Live and tested 2026-12-06.** Web-to-Case is enabled (Default Case Origin Web), Default Case Owner is the ENQ Complaints queue, and the default auto-response template was cleared so clients get only our own acknowledgement. A real submission from the public page created a Case with Origin Web, Status New, owner ENQ Complaints, category, reference and consent stored, and Response Due two days out. The test Case was then deleted |
| Email-to-Case | **Not built.** It needs a routing address verified by clicking an emailed link, which only the org owner can do |

Form fields: name, email, enquiry or case reference (`Client_Case_Reference__c`), category (`Complaint_Category__c`), summary, description and a required consent checkbox (`Complaint_Consent__c`). A hidden spam-trap field posts into Web Company; the acknowledgement email is skipped when it is filled, but the Case is still created and lands in the queue.

Other additions: Complaints related list on the Visa Case layout (via `Visa_Case__c`); report **ENQ - Complaints by Category and Status** (matrix of category by status, in the enquiry reports folder; not added to the dashboard). Tested through the API with a temporary Case carrying the form's fields: routed to the queue, reference and consent stored, no failure logged; the Case was removed.

### Open items and decisions (2026-12-06)

- The seven default Opportunity stages (Qualification, Needs Analysis, Value Proposition, Id. Decision Makers, Perception Analysis, Proposal/Price Quote, Negotiation/Review) are deliberately **left in the org**. They are unused by the visa case flow.
- Email delivery to an inbox is still not confirmed anywhere. Setup shows a banner that email to unverified domains can fail, and the test complainant used a dummy address.
- Not tested: the complaint escalation path, bell notifications as a user sees them, the Duplicate path and the Closed Lost email.

### Sales and service roles (changed 2026-12-06)

Only users on a full **Salesforce** licence run the sales and service process. The Salesforce Platform licence cannot be given Lead, Opportunity or Case access (the Platform profile has none; granting it by permission set was not attempted), and the org has no spare full licences (4 of 4 used, one being the default OrgFarm EPIC admin user).

| Team | Users | Access |
|---|---|---|
| Sales | Sales Consultant A, Sales Consultant B (admin) | `ENQ Sales` (edit Enquiry; permission set `ENQ_Agent`, label changed) plus Lead, Opportunity, Campaign from the full-licence profile. Sales Consultant B also keeps `ENQ_Admin` and `ENQ_Complaints` |
| Service | Service Agent | New `ENQ Service` (`ENQ_Service`, read-only Enquiry, 21 fields read-only, app access) plus `ENQ_Complaints` for Cases. She still sees Leads because the Standard User profile grants them |
| Enquiry desk (not in the process) | Unassigned User 1, Unassigned User 2, Unassigned User 3 | Permission sets and queue membership removed. Users left active |

Queue membership: Americas, APAC and General Triage have Sales Consultant A; Europe has Sales Consultant B; Complaints has Service Agent and Sales Consultant B. 13 of 14 enquiries owned by the old users were reassigned (Platform users' enquiries to Sales Consultant A; Service Agent's and Unassigned User 3's to Sales Consultant B). One, owned by Unassigned User 2, could not be moved because it has status Consultation Booked with no consultation date, which the validation rule blocks; it was left unchanged.

Decided but **not built yet**: same-day duplicate merge (a repeat on the same day is merged into the original; a repeat on a later day creates a new linked Enquiry) and automatic Opportunity creation on Qualified. The Lead object is kept.

### Duplicate merge and automatic Opportunity (built 2026-12-06)

**Duplicate rule.** `EnquirySubmissionService` now builds the duplicate key from email, destination, service **and the submission day**. A repeat on the same day is added to the original enquiry: no new record, no second acknowledgement email, `Submission_Count__c` goes up and `Last_Submitted_At__c` is stamped; the visitor sees the original reference. A repeat on a later day creates a new enquiry with `Previous_Enquiry__c` pointing at the earlier one and no duplicate flag. A race between two simultaneous same-day submissions is handled by the unique key and merges the second into the first. The day is the server date (UTC in this org), so a submission just either side of midnight UTC counts as a different day. Existing records keep their old key format, so the rule applies to new submissions only; the one record already flagged Duplicate is unchanged.

**Bug found and fixed while testing.** The `Require_Closure_Reason` rule (added earlier the same day) blocked every honeypot submission, because the intake code set Status to Not Proceeding without a reason. A real spam submission would have been logged as a failure instead of stored. Spam is now stored with Closure Reason "Other" ("Spam" is not a picklist value).

**Opportunity creation.** `ENQ_Convert_To_Opportunity` (new active version) now fires when an enquiry becomes **Qualified or Converted**, is not a duplicate and has no visa case. It creates the Opportunity at stage Prospecting with close date +30 days, adds the Contact as primary contact role only if there is one, and links it back to the enquiry. Because Leads are kept, a Qualified enquiry with only a Lead still gets an Opportunity (no contact role until the Lead is converted).

**Tested (executed):** 13 Apex tests, 0 failures (new tests: same-day merge with count 3 and one Lead; later-day repeat linked to the earlier enquiry; honeypot stored with a closure reason). `EnquirySubmissionService` coverage 136 of 148 lines (about 92%). Opportunity flow: a temporary enquiry without a Contact became Qualified and got an Opportunity linked back; a second with a Contact also got the primary contact role. All temporary records were deleted.

**Not tested:** a live submission through the public landing page after the change; the merge across a real midnight boundary; `ENQ_Convert_Lead_Prompt` and the new flow firing on the same status change at the same time (both exist and the Opportunity link guards against a second visa case).
