/** Controller for the EnquiryLanding Visualforce page. Holds bindable properties, builds the Request, delegates to EnquirySubmissionService. */
public with sharing class EnquiryFormController {
    public String firstName { get; set; }
    public String lastName { get; set; }
    public String email { get; set; }
    public String phone { get; set; }
    public String country { get; set; }
    public String destination { get; set; }
    public String service { get; set; }
    public String contactMethod { get; set; }
    public String honeypot { get; set; }
    public Boolean processingConsent { get; set; }
    public Boolean marketingConsent { get; set; }
    public Boolean done { get; set; }
    public String reference { get; set; }
    public String banner { get; set; }
    public Map<String, String> errs { get; set; }
    private String token;
    private String utmSource; private String utmMedium; private String utmCampaign;
    public static final String CONSENT_VERSION = 'v1-DRAFT-unreviewed';

    public EnquiryFormController() {
        done = false; errs = new Map<String, String>();
        Map<String, String> p = ApexPages.currentPage().getParameters();
        utmSource = p.get('utm_source'); utmMedium = p.get('utm_medium'); utmCampaign = p.get('utm_campaign');
        destination = p.get('dest'); service = p.get('service');
        contactMethod = 'Email'; processingConsent = false; marketingConsent = false;
        token = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
    }

    public PageReference submitForm() {
        EnquirySubmissionService.Request r = new EnquirySubmissionService.Request();
        r.firstName = firstName; r.lastName = lastName; r.email = email; r.phone = phone; r.country = country;
        r.destination = destination; r.service = service; r.contactMethod = contactMethod; r.honeypot = honeypot;
        r.processingConsent = processingConsent; r.marketingConsent = marketingConsent;
        r.campaignSource = utmSource; r.utmMedium = utmMedium; r.campaignName = utmCampaign;
        r.token = token; r.consentVersion = CONSENT_VERSION;
        EnquirySubmissionService.Result res = EnquirySubmissionService.submit(r);
        errs = res.fieldErrors;
        if (res.success) { done = true; reference = res.reference; banner = null; } else { banner = res.message; }
        return null;
    }

    public String getErr_lastName() { return errs.get('lastName'); }
    public String getErr_email() { return errs.get('email'); }
    public String getErr_phone() { return errs.get('phone'); }
    public String getErr_country() { return errs.get('country'); }
    public String getErr_destination() { return errs.get('destination'); }
    public String getErr_service() { return errs.get('service'); }
    public String getErr_contactMethod() { return errs.get('contactMethod'); }
    public String getErr_processingConsent() { return errs.get('processingConsent'); }

    public List<SelectOption> getDestinations() { return opts(Marketing_Enquiry__c.Destination_Country__c, 'Select a country'); }
    public List<SelectOption> getServices() { return opts(Marketing_Enquiry__c.Immigration_Service__c, 'Select a service'); }
    public List<SelectOption> getMethods() { return opts(Marketing_Enquiry__c.Preferred_Contact_Method__c, null); }

    private static List<SelectOption> opts(Schema.SObjectField f, String placeholder) {
        List<SelectOption> o = new List<SelectOption>();
        if (placeholder != null) { o.add(new SelectOption('', placeholder)); }
        for (Schema.PicklistEntry p : f.getDescribe().getPicklistValues()) { if (p.isActive()) { o.add(new SelectOption(p.getValue(), p.getLabel())); } }
        return o;
    }
}