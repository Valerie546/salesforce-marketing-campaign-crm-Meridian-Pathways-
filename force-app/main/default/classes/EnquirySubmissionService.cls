/**
 * Meridian Pathways - enquiry intake service (native Salesforce).
 * Runs WITHOUT SHARING on purpose: the Site guest user cannot see Contacts/Leads but we must match by email.
 * Never returns Contact/Lead data to the caller - only a reference number.
 * Guarantee: a submission is stored as Marketing_Enquiry__c or logged in Enquiry_Failure__c with a replay payload.
 * Duplicate rule: the same email, destination and service on the SAME DAY is merged into the original enquiry
 * (no new record, no second email). On a LATER day it is a new enquiry linked to the earlier one.
 */
public without sharing class EnquirySubmissionService {

    public class Request {
        public String firstName; public String lastName; public String email; public String phone;
        public String country; public String destination; public String service; public String contactMethod;
        public String campaignSource; public String utmMedium; public String campaignName;
        public String token; public String consentVersion; public String honeypot;
        public Boolean processingConsent; public Boolean marketingConsent;
    }

    public class Result {
        public Boolean success = false;
        public String reference;
        public String message;
        public Boolean duplicate = false;
        public Boolean existingContact = false;
        public Id enquiryId;
        public Map<String, String> fieldErrors = new Map<String, String>();
    }

    public class EnquiryException extends Exception {}

    @TestVisible private static Boolean forceFailure = false;
    private static final Pattern EMAIL_RX = Pattern.compile('^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
    private static final Integer RATE_LIMIT_PER_HOUR = 5;

    public static Result submit(Request r) {
        Result res = new Result();
        if (r == null) { res.message = 'No data received.'; return res; }
        validate(r, res);
        if (!res.fieldErrors.isEmpty()) {
            res.message = 'Please correct the highlighted fields.';
            return res;
        }
        Savepoint sp = Database.setSavepoint();
        try {
            if (forceFailure) { throw new EnquiryException('Forced failure for test'); }
            String token = String.isBlank(r.token) ? EncodingUtil.convertToHex(Crypto.generateAesKey(128)) : r.token;
            List<Marketing_Enquiry__c> prior = [SELECT Id, Name FROM Marketing_Enquiry__c WHERE Submission_Token__c = :token LIMIT 1];
            if (!prior.isEmpty()) {
                res.success = true; res.reference = prior[0].Name; res.enquiryId = prior[0].Id;
                res.message = 'We already have this submission.';
                return res;
            }
            String email = r.email.trim().toLowerCase();
            Boolean spam = String.isNotBlank(r.honeypot) || recentCount(email) >= RATE_LIMIT_PER_HOUR;
            String key = (email + '|' + r.destination + '|' + r.service + '|' + String.valueOf(Date.today())).toLowerCase();

            // Same person, same enquiry, same day: add to the original instead of creating another record.
            if (!spam) {
                List<Marketing_Enquiry__c> sameDay = [SELECT Id, Name, Submission_Count__c FROM Marketing_Enquiry__c WHERE Dedup_Key__c = :key LIMIT 1];
                if (!sameDay.isEmpty()) { return addToOriginal(sameDay[0], res); }
            }

            Marketing_Enquiry__c e = new Marketing_Enquiry__c(
                First_Name__c = r.firstName, Last_Name__c = r.lastName.trim(), Email__c = email, Phone__c = r.phone,
                Country_Of_Residence__c = r.country, Destination_Country__c = r.destination,
                Immigration_Service__c = r.service, Preferred_Contact_Method__c = r.contactMethod,
                Campaign_Source__c = trunc(r.campaignSource, 100), UTM_Medium__c = trunc(r.utmMedium, 100),
                Processing_Consent__c = r.processingConsent == true, Marketing_Consent__c = r.marketingConsent == true,
                Consent_Timestamp__c = System.now(), Consent_Text_Version__c = r.consentVersion,
                Submitted_At__c = System.now(), Last_Submitted_At__c = System.now(), Submission_Count__c = 1,
                Submission_Token__c = token, Status__c = 'New',
                Is_Suspected_Spam__c = spam);

            if (String.isNotBlank(r.campaignName)) {
                List<Campaign> cmp = [SELECT Id FROM Campaign WHERE Name = :r.campaignName AND IsActive = true LIMIT 1];
                if (!cmp.isEmpty()) { e.Campaign__c = cmp[0].Id; }
            }

            List<Contact> contacts = [SELECT Id FROM Contact WHERE Email = :email LIMIT 3];
            if (contacts.size() == 1) { e.Contact__c = contacts[0].Id; e.Match_Method__c = 'Exact email'; res.existingContact = true; }
            else if (contacts.size() > 1) { e.Match_Method__c = 'Multiple matches'; e.Needs_Review__c = true; }
            else { e.Match_Method__c = 'No match'; }

            if (spam) {
                // Closure_Reason__c is required by the Require_Closure_Reason rule whenever Status is Not Proceeding.
                e.Status__c = 'Not Proceeding'; e.Closure_Reason__c = 'Other'; e.Needs_Review__c = true;
            } else {
                e.Dedup_Key__c = key;
                // A repeat on a later day is a new enquiry, linked to the most recent earlier one.
                List<Marketing_Enquiry__c> earlier = [SELECT Id, Contact__c, Lead__c FROM Marketing_Enquiry__c
                    WHERE Email__c = :email AND Destination_Country__c = :r.destination AND Immigration_Service__c = :r.service
                    AND Is_Suspected_Spam__c = false ORDER BY Submitted_At__c DESC LIMIT 1];
                if (!earlier.isEmpty()) {
                    e.Previous_Enquiry__c = earlier[0].Id;
                    if (e.Contact__c == null) { e.Contact__c = earlier[0].Contact__c; }
                    if (e.Lead__c == null) { e.Lead__c = earlier[0].Lead__c; }
                }
            }

            if (e.Contact__c == null && !spam && e.Match_Method__c == 'No match' && e.Lead__c == null) {
                e.Lead__c = findOrCreateLead(r, email);
            }

            try {
                insert e;
            } catch (DmlException de) {
                // Two same-day submissions racing each other: the unique key rejects the second, so add it to the first.
                if (de.getDmlType(0) == StatusCode.DUPLICATE_VALUE && e.Dedup_Key__c != null) {
                    List<Marketing_Enquiry__c> d2 = [SELECT Id, Name, Submission_Count__c FROM Marketing_Enquiry__c WHERE Dedup_Key__c = :key LIMIT 1];
                    if (d2.isEmpty()) { throw de; }
                    return addToOriginal(d2[0], res);
                } else { throw de; }
            }

            res.enquiryId = e.Id;
            res.reference = [SELECT Name FROM Marketing_Enquiry__c WHERE Id = :e.Id].Name;
            res.success = true;
            res.message = 'Thank you - your enquiry has been received.';

            if (!spam) {
                enrichContact(e);
                addCampaignMember(e);
                sendAcknowledgement(e, res.reference);
            }
            return res;
        } catch (Exception ex) {
            Database.rollback(sp);
            return logFailure(r, ex, res);
        }
    }

    private static Result addToOriginal(Marketing_Enquiry__c original, Result res) {
        Integer n = original.Submission_Count__c == null ? 1 : Integer.valueOf(original.Submission_Count__c);
        update new Marketing_Enquiry__c(Id = original.Id, Submission_Count__c = n + 1, Last_Submitted_At__c = System.now());
        res.success = true; res.duplicate = true; res.enquiryId = original.Id; res.reference = original.Name;
        res.message = 'We already have your enquiry from today, so we have added this to it.';
        return res;
    }

    private static Id findOrCreateLead(Request r, String email) {
        List<Lead> existing = [SELECT Id FROM Lead WHERE Email = :email AND IsConverted = false LIMIT 1];
        if (!existing.isEmpty()) { return existing[0].Id; }
        Lead l = new Lead(FirstName = r.firstName, LastName = r.lastName.trim(), Email = email, Phone = r.phone,
            Company = 'Individual - ' + r.lastName.trim(), LeadSource = 'Web',
            Description = 'Web enquiry: ' + r.service + ' -> ' + r.destination + '. Residing in ' + r.country + '.');
        insert l;
        return l.Id;
    }

    private static void enrichContact(Marketing_Enquiry__c e) {
        if (e.Contact__c == null) { return; }
        Contact c = [SELECT Id, Original_Campaign_Source__c FROM Contact WHERE Id = :e.Contact__c];
        if (String.isBlank(c.Original_Campaign_Source__c) && String.isNotBlank(e.Campaign_Source__c)) { c.Original_Campaign_Source__c = e.Campaign_Source__c; }
        c.Latest_Enquiry_Date__c = e.Submitted_At__c;
        if (e.Marketing_Consent__c) { c.Marketing_Consent_Date__c = Date.today(); }
        update c;
    }

    private static void addCampaignMember(Marketing_Enquiry__c e) {
        if (e.Campaign__c == null || (e.Contact__c == null && e.Lead__c == null)) { return; }
        List<CampaignMember> existing = e.Contact__c != null
            ? [SELECT Id FROM CampaignMember WHERE CampaignId = :e.Campaign__c AND ContactId = :e.Contact__c LIMIT 1]
            : [SELECT Id FROM CampaignMember WHERE CampaignId = :e.Campaign__c AND LeadId = :e.Lead__c LIMIT 1];
        if (!existing.isEmpty()) { return; }
        CampaignMember m = new CampaignMember(CampaignId = e.Campaign__c);
        if (e.Contact__c != null) { m.ContactId = e.Contact__c; } else { m.LeadId = e.Lead__c; }
        Database.insert(m, false);
    }

    private static Integer recentCount(String email) {
        Datetime since = System.now().addHours(-1);
        return [SELECT COUNT() FROM Marketing_Enquiry__c WHERE Email__c = :email AND Submitted_At__c >= :since];
    }

    private static void sendAcknowledgement(Marketing_Enquiry__c e, String reference) {
        try {
            Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
            m.setToAddresses(new List<String>{ e.Email__c });
            m.setSubject('We have received your enquiry (' + reference + ')');
            m.setHtmlBody(EnquiryEmailBuilder.html(e.First_Name__c, reference, e.Destination_Country__c, e.Immigration_Service__c, e.Preferred_Contact_Method__c));
            m.setPlainTextBody(EnquiryEmailBuilder.text(e.First_Name__c, reference, e.Destination_Country__c, e.Immigration_Service__c));
            m.setSaveAsActivity(false);
            Messaging.SendEmailResult[] rs = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ m }, false);
            if (rs[0].isSuccess()) {
                update new Marketing_Enquiry__c(Id = e.Id, Acknowledgement_Sent_At__c = System.now());
            } else {
                insert new Enquiry_Failure__c(Error_Category__c = 'Email', Submission_Token__c = e.Submission_Token__c, Internal_Message__c = 'Acknowledgement email failed for ' + reference + ': ' + rs[0].getErrors()[0].getMessage());
            }
        } catch (Exception ex) {
            insert new Enquiry_Failure__c(Error_Category__c = 'Email', Submission_Token__c = e.Submission_Token__c, Internal_Message__c = 'Acknowledgement email exception for ' + reference + ': ' + ex.getMessage());
        }
    }

    private static Result logFailure(Request r, Exception ex, Result res) {
        res.success = false;
        try {
            insert new Enquiry_Failure__c(Error_Category__c = (ex instanceof DmlException) ? 'Save' : 'Unexpected',
                Submission_Token__c = r.token, Internal_Message__c = trunc(ex.getTypeName() + ': ' + ex.getMessage() + ' @ ' + ex.getStackTraceString(), 4000),
                Replay_Payload__c = trunc(JSON.serialize(r), 32000));
            res.message = 'We could not complete your enquiry just now, but your details have been saved and our team will follow up.';
        } catch (Exception logEx) {
            res.message = 'Sorry, something went wrong. Please try again in a few minutes.';
        }
        return res;
    }

    private static void validate(Request r, Result res) {
        if (String.isBlank(r.lastName)) { res.fieldErrors.put('lastName', 'Last name is required.'); }
        if (String.isBlank(r.email) || !EMAIL_RX.matcher(r.email.trim()).matches()) { res.fieldErrors.put('email', 'Enter a valid email address.'); }
        if (String.isBlank(r.country)) { res.fieldErrors.put('country', 'Country of residence is required.'); }
        if (!allowed(Marketing_Enquiry__c.Destination_Country__c, r.destination)) { res.fieldErrors.put('destination', 'Choose a destination country.'); }
        if (!allowed(Marketing_Enquiry__c.Immigration_Service__c, r.service)) { res.fieldErrors.put('service', 'Choose a service.'); }
        if (!allowed(Marketing_Enquiry__c.Preferred_Contact_Method__c, r.contactMethod)) { res.fieldErrors.put('contactMethod', 'Choose how we should contact you.'); }
        if (r.processingConsent != true) { res.fieldErrors.put('processingConsent', 'We need your consent to contact you about this enquiry.'); }
        if (String.isNotBlank(r.phone) && r.phone.replaceAll('[^0-9]', '').length() < 7) { res.fieldErrors.put('phone', 'Enter a valid phone number or leave it blank.'); }
    }

    private static Boolean allowed(Schema.SObjectField f, String v) {
        if (String.isBlank(v)) { return false; }
        for (Schema.PicklistEntry p : f.getDescribe().getPicklistValues()) { if (p.getValue() == v) { return true; } }
        return false;
    }

    private static String trunc(String s, Integer n) { return s == null ? null : (s.length() > n ? s.substring(0, n) : s); }
}