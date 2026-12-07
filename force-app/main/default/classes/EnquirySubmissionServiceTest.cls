@IsTest
private class EnquirySubmissionServiceTest {
    private static EnquirySubmissionService.Request req(String email) {
        EnquirySubmissionService.Request r = new EnquirySubmissionService.Request();
        r.firstName = 'Service Agent'; r.lastName = 'Okafor'; r.email = email; r.phone = '+44 20 7946 0000';
        r.country = 'Nigeria'; r.destination = 'Canada'; r.service = 'Skilled Worker Visa'; r.contactMethod = 'Email';
        r.campaignSource = 'google'; r.utmMedium = 'cpc'; r.consentVersion = 'v1-draft';
        r.processingConsent = true; r.marketingConsent = true; r.token = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        return r;
    }

    @IsTest static void newPersonCreatesEnquiryAndLead() {
        Test.startTest();
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(req('new.person@example.com'));
        Test.stopTest();
        System.assert(res.success, res.message);
        Marketing_Enquiry__c e = [SELECT Match_Method__c, Lead__c, Contact__c, Status__c, Is_Duplicate__c, Processing_Consent__c, Consent_Timestamp__c, Name, Submission_Count__c FROM Marketing_Enquiry__c WHERE Id = :res.enquiryId];
        System.assertEquals('No match', e.Match_Method__c);
        System.assertNotEquals(null, e.Lead__c);
        System.assertEquals(null, e.Contact__c);
        System.assertEquals('New', e.Status__c);
        System.assertEquals(false, e.Is_Duplicate__c);
        System.assertEquals(1, e.Submission_Count__c);
        System.assertNotEquals(null, e.Consent_Timestamp__c);
        System.assertEquals(e.Name, res.reference);
    }

    @IsTest static void existingContactIsMatchedAndEnriched() {
        Contact c = new Contact(LastName = 'Okafor', Email = 'known@example.com');
        insert c;
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(req('KNOWN@example.com'));
        System.assert(res.success, res.message);
        System.assert(res.existingContact);
        Marketing_Enquiry__c e = [SELECT Contact__c, Lead__c, Match_Method__c FROM Marketing_Enquiry__c WHERE Id = :res.enquiryId];
        System.assertEquals(c.Id, e.Contact__c);
        System.assertEquals(null, e.Lead__c);
        System.assertEquals('Exact email', e.Match_Method__c);
        Contact after = [SELECT Original_Campaign_Source__c, Latest_Enquiry_Date__c, Marketing_Consent_Date__c FROM Contact WHERE Id = :c.Id];
        System.assertEquals('google', after.Original_Campaign_Source__c);
        System.assertNotEquals(null, after.Latest_Enquiry_Date__c);
        System.assertNotEquals(null, after.Marketing_Consent_Date__c);
    }

    @IsTest static void originalCampaignSourceIsNeverOverwritten() {
        Contact c = new Contact(LastName = 'Okafor', Email = 'keep@example.com', Original_Campaign_Source__c = 'facebook');
        insert c;
        EnquirySubmissionService.submit(req('keep@example.com'));
        System.assertEquals('facebook', [SELECT Original_Campaign_Source__c FROM Contact WHERE Id = :c.Id].Original_Campaign_Source__c);
    }

    @IsTest static void sameDayRepeatIsMergedIntoOriginal() {
        EnquirySubmissionService.Result first = EnquirySubmissionService.submit(req('dupe@example.com'));
        EnquirySubmissionService.Result second = EnquirySubmissionService.submit(req('dupe@example.com'));
        EnquirySubmissionService.Result third = EnquirySubmissionService.submit(req('dupe@example.com'));
        System.assert(first.success && second.success && third.success);
        System.assert(!first.duplicate);
        System.assert(second.duplicate && third.duplicate);
        System.assertEquals(first.enquiryId, second.enquiryId);
        System.assertEquals(first.reference, third.reference);
        System.assertEquals(1, [SELECT COUNT() FROM Marketing_Enquiry__c WHERE Email__c = 'dupe@example.com']);
        System.assertEquals(3, [SELECT Submission_Count__c FROM Marketing_Enquiry__c WHERE Id = :first.enquiryId].Submission_Count__c);
        System.assertEquals(1, [SELECT COUNT() FROM Lead WHERE Email = 'dupe@example.com']);
    }

    @IsTest static void repeatOnALaterDayCreatesLinkedEnquiry() {
        EnquirySubmissionService.Result first = EnquirySubmissionService.submit(req('later@example.com'));
        // Make the first enquiry look like it was sent yesterday.
        update new Marketing_Enquiry__c(Id = first.enquiryId, Submitted_At__c = System.now().addDays(-1),
            Dedup_Key__c = ('later@example.com|Canada|Skilled Worker Visa|' + String.valueOf(Date.today().addDays(-1))).toLowerCase());
        EnquirySubmissionService.Result second = EnquirySubmissionService.submit(req('later@example.com'));
        System.assert(second.success, second.message);
        System.assert(!second.duplicate);
        System.assertNotEquals(first.enquiryId, second.enquiryId);
        Marketing_Enquiry__c e = [SELECT Previous_Enquiry__c, Is_Duplicate__c, Status__c, Lead__c, Submission_Count__c FROM Marketing_Enquiry__c WHERE Id = :second.enquiryId];
        System.assertEquals(first.enquiryId, e.Previous_Enquiry__c);
        System.assertEquals(false, e.Is_Duplicate__c);
        System.assertEquals('New', e.Status__c);
        System.assertEquals(1, e.Submission_Count__c);
        System.assertEquals(1, [SELECT COUNT() FROM Lead WHERE Email = 'later@example.com']);
    }

    @IsTest static void sameTokenIsIdempotent() {
        EnquirySubmissionService.Request r = req('idem@example.com');
        EnquirySubmissionService.Result a = EnquirySubmissionService.submit(r);
        EnquirySubmissionService.Result b = EnquirySubmissionService.submit(r);
        System.assertEquals(a.enquiryId, b.enquiryId);
        System.assertEquals(1, [SELECT COUNT() FROM Marketing_Enquiry__c WHERE Email__c = 'idem@example.com']);
    }

    @IsTest static void missingConsentAndBadEmailAreRejected() {
        EnquirySubmissionService.Request r = req('not-an-email');
        r.processingConsent = false;
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(r);
        System.assert(!res.success);
        System.assert(res.fieldErrors.containsKey('email'));
        System.assert(res.fieldErrors.containsKey('processingConsent'));
        System.assertEquals(0, [SELECT COUNT() FROM Marketing_Enquiry__c]);
    }

    @IsTest static void invalidPicklistValueIsRejected() {
        EnquirySubmissionService.Request r = req('pick@example.com');
        r.destination = 'Atlantis';
        System.assert(EnquirySubmissionService.submit(r).fieldErrors.containsKey('destination'));
    }

    @IsTest static void honeypotIsStoredAsSpamNotDiscarded() {
        EnquirySubmissionService.Request r = req('bot@example.com');
        r.honeypot = 'http://spam.example';
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(r);
        System.assert(res.success);
        Marketing_Enquiry__c e = [SELECT Is_Suspected_Spam__c, Status__c, Lead__c, Dedup_Key__c FROM Marketing_Enquiry__c WHERE Id = :res.enquiryId];
        System.assert(e.Is_Suspected_Spam__c);
        System.assertEquals('Not Proceeding', e.Status__c);
        System.assertEquals(null, e.Lead__c);
        System.assertEquals(null, e.Dedup_Key__c);
        System.assertEquals(0, [SELECT COUNT() FROM Lead WHERE Email = 'bot@example.com']);
    }

    @IsTest static void multipleContactMatchesNeedReview() {
        insert new List<Contact>{ new Contact(LastName = 'A', Email = 'twin@example.com'), new Contact(LastName = 'B', Email = 'twin@example.com') };
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(req('twin@example.com'));
        Marketing_Enquiry__c e = [SELECT Match_Method__c, Needs_Review__c, Contact__c FROM Marketing_Enquiry__c WHERE Id = :res.enquiryId];
        System.assertEquals('Multiple matches', e.Match_Method__c);
        System.assert(e.Needs_Review__c);
        System.assertEquals(null, e.Contact__c);
    }

    @IsTest static void unexpectedFailureIsLoggedWithReplayPayload() {
        EnquirySubmissionService.forceFailure = true;
        EnquirySubmissionService.Request r = req('fail@example.com');
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(r);
        System.assert(!res.success);
        System.assertEquals(0, [SELECT COUNT() FROM Marketing_Enquiry__c]);
        List<Enquiry_Failure__c> f = [SELECT Replay_Payload__c, Submission_Token__c FROM Enquiry_Failure__c];
        System.assertEquals(1, f.size());
        System.assert(f[0].Replay_Payload__c.contains('fail@example.com'));
        System.assertEquals(r.token, f[0].Submission_Token__c);
    }

    @IsTest static void campaignAttributionCreatesMember() {
        Campaign c = new Campaign(Name = 'Canada Skilled Worker Spring', IsActive = true);
        insert c;
        EnquirySubmissionService.Request r = req('camp@example.com');
        r.campaignName = 'Canada Skilled Worker Spring';
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(r);
        System.assertEquals(c.Id, [SELECT Campaign__c FROM Marketing_Enquiry__c WHERE Id = :res.enquiryId].Campaign__c);
        System.assertEquals(1, [SELECT COUNT() FROM CampaignMember WHERE CampaignId = :c.Id]);
    }

    @IsTest static void emailBuilderEscapesHtml() {
        String h = EnquiryEmailBuilder.html('<b>X</b>', 'ENQ-00001', 'Canada', 'Student Visa', 'Email');
        System.assert(!h.contains('<b>X</b>'));
        System.assert(h.contains('ENQ-00001'));
    }
}