/** Builds the acknowledgement email. NATIVE SALESFORCE email (Messaging API) - not a Marketing Cloud template. */
public with sharing class EnquiryEmailBuilder {
    public static String html(String firstName, String ref, String destination, String service, String method) {
        String name = String.isBlank(firstName) ? 'there' : firstName.escapeHtml4();
        return '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Enquiry received</title></head>'
        + '<body style="margin:0;padding:0;background:#f3efe8;font-family:Georgia,\'Times New Roman\',serif;color:#1f2a37;">'
        + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f3efe8;"><tr><td align="center" style="padding:24px 12px;">'
        + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background:#ffffff;border-radius:6px;overflow:hidden;">'
        + '<tr><td style="background:#14323f;padding:28px 32px;"><div style="font-family:Arial,sans-serif;font-size:12px;letter-spacing:2px;color:#d9b36c;text-transform:uppercase;">Meridian Pathways</div>'
        + '<div style="font-size:26px;color:#ffffff;margin-top:8px;line-height:1.25;">We have your enquiry, ' + name + '.</div></td></tr>'
        + '<tr><td style="padding:28px 32px;font-size:16px;line-height:1.6;">'
        + '<p style="margin:0 0 16px;">Thank you for getting in touch. A consultant who handles <strong>' + service.escapeHtml4() + '</strong> applications for <strong>' + destination.escapeHtml4() + '</strong> will review your details and contact you by <strong>' + method.escapeHtml4() + '</strong>, normally within one working day.</p>'
        + '<table role="presentation" cellpadding="0" cellspacing="0" style="background:#f8f5ef;border-left:4px solid #d9b36c;width:100%;margin:20px 0;"><tr><td style="padding:14px 18px;font-family:Arial,sans-serif;font-size:14px;">Your reference<br><span style="font-size:22px;font-weight:bold;color:#14323f;">' + ref.escapeHtml4() + '</span></td></tr></table>'
        + '<p style="margin:0 0 8px;">Quote this reference if you call or reply. Meanwhile, it helps to have your passport details and any prior visa history to hand.</p>'
        + '</td></tr>'
        + '<tr><td style="padding:20px 32px;background:#f8f5ef;font-family:Arial,sans-serif;font-size:12px;line-height:1.5;color:#5b6773;">You are receiving this because you submitted an enquiry on our website and agreed to be contacted about it. This message is not legal advice and does not guarantee any immigration outcome. Meridian Pathways is a fictional demo organisation.</td></tr>'
        + '</table></td></tr></table></body></html>';
    }
    public static String text(String firstName, String ref, String destination, String service) {
        return 'Hello ' + (String.isBlank(firstName) ? 'there' : firstName) + ',\n\nThank you for your enquiry about ' + service + ' for ' + destination + '. A consultant will contact you within one working day.\n\nYour reference: ' + ref + '\n\nMeridian Pathways (fictional demo organisation). This is not legal advice.';
    }
}