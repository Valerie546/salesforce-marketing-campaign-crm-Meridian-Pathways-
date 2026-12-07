# Meridian Pathways: Salesforce marketing campaign and enquiry-to-case solution

A portfolio project: an end-to-end marketing lead-capture, routing, opportunity and complaint-handling solution on Salesforce, built around an immigration consultancy use case. Declarative first (Flows, queues, validation rules, permission sets, reports), with Apex only where declarative could not do the job.

**Status:** v1, Enquiry-based design. Work in progress.

## What it does
- **Public enquiry form** on a Salesforce Site (Visualforce) with consent capture, honeypot and rate-limit spam protection
- **Instant confirmation** with a reference number, plus an acknowledgement email
- **Routing:** regional queues and owner assignment, with in-app notification to the assignee
- **Duplicate handling:** same-day repeats are merged into the original enquiry; later repeats are linked to the earlier one
- **Guided stages:** a Lightning Path (New, Contacted, Qualified, Consultation Booked, Converted, Not Proceeding, Duplicate), with validation rules and tasks created at each stage
- **Automatic Opportunity** when an enquiry reaches Qualified, with the contact role and campaign attached
- **Complaints:** public complaint form creating Cases, acknowledgement and closure emails, SLA escalation
- **Campaign attribution** and reporting

## Why Apex at all
Idempotent submissions, safe handling of two identical submissions arriving together, and the same-day merge are not expressible in Flow. Everything else is declarative.

## Repository contents
| Path | Contents |
|---|---|
| `docs/Solution_Design.md` | Full technical design, test evidence, roles and licences |
| `docs/Showcase_Pack.md` | Summary of design decisions and results |
| `force-app/main/default/classes/` | `EnquirySubmissionService` (intake service) and its test class |
| `docs/screenshots/` | Screenshots (add yours here) |

**Not yet exported:** custom object and field metadata, Flows, permission sets, queues, the Path and report definitions currently live in the Salesforce org only. They can be retrieved with the Salesforce CLI (`sf project retrieve start`) and added in a later commit.

## Testing
`EnquirySubmissionServiceTest` has 13 tests covering new, matched, duplicate, later-day, idempotent, invalid input, spam, failure logging and campaign attribution. They passed at the last run; rerun them after any change.

## Notes
Meridian Pathways is a demonstration organisation. Consent wording is a draft placeholder, not legal advice.
