// Subject, recipient, HTML and numbers are controlled by Apex. Agent text is escaped.
public with sharing class M07CoachEmail {
    public class MailException extends Exception {}
    @TestVisible private static Id testRecipient;
    @TestVisible private static Boolean simulateFailure=false;

    public static void deliver(
    M07CoachFacts facts,
    List<String> lines,
    Boolean generated
) {
    M07Coach.requireAccess();

    if (facts == null || lines == null ||
        lines.size() != 3 || generated == null) {
        throw new MailException(
            'M07_MAIL_INPUT: incomplete report.'
        );
    }

    Messaging.SingleEmailMessage mail =
        new Messaging.SingleEmailMessage();

    mail.setToAddresses(
        new String[]{UserInfo.getUserEmail()}
    );

    mail.setSaveAsActivity(false);
    mail.setUseSignature(false);

    String mode = generated
        ? (facts.sample ? 'Sample review' : 'Daily review')
        : 'Email check';

    mail.setSubject(
        'MARK 07 | ' + mode + ' | ' + String.valueOf(facts.day)
    );

    mail.setPlainTextBody(plain(facts, lines, generated));
    mail.setHtmlBody(html(facts, lines, generated));

    if (Test.isRunningTest()) {
        testRecipient = UserInfo.getUserId();
        if (simulateFailure) throw failed();
    }

    try {
        Messaging.SendEmailResult[] results =
            Messaging.sendEmail(
                new Messaging.SingleEmailMessage[]{mail},
                false
            );

        for (Messaging.SendEmailResult res : results) {
            if (res.isSuccess()) {
                System.debug('MARK07: Email accepted successfully.');
            } else {
                for (Messaging.SendEmailError err : res.getErrors()) {
                    System.debug(
                        'MARK07 EMAIL ERROR: ' +
                        err.getStatusCode() + ' - ' +
                        err.getMessage()
                    );
                }
                throw failed();
            }
        }
    } catch (Exception e) {
        System.debug('MARK07 EMAIL EXCEPTION: ' + e.getMessage());
        throw failed();
    }
}

    private static MailException failed(){
        return new MailException('M07_MAIL: check Send Email, deliverability, verified sender and org email limits.');
    }

    private static String originText(M07CoachFacts f,Boolean generated){
        if(!generated)return 'Email check · sample scores and fixed example text';
        return f.sample ? 'Agentforce · sample scores' : 'Agentforce · your recorded scores';
    }
    private static List<String> headings(){
        return new List<String>{'What went well','What to notice','One step for tomorrow'};
    }
    private static String valueText(Decimal n){
        return String.valueOf(n.setScale(1,RoundingMode.HALF_UP));
    }
    private static String earlier(M07CoachFacts f,String k){
        Integer countValue=f.priorCount.get(k);
        return countValue<3 ? 'Too few days' : valueText(f.priorMean.get(k))+' ('+countValue+' days)';
    }

    @TestVisible private static String plain(M07CoachFacts f,List<String> lines,Boolean generated){
        List<String> textLines=new List<String>{'MARK 07 | '+String.valueOf(f.day),originText(f,generated),'',
            'Scores out of 100 | selected day vs earlier average'};
        for(String k:M07CoachFacts.metrics()){
            if(f.current.containsKey(k))textLines.add(k.capitalize()+'  '+valueText(f.current.get(k))+'  /  '+earlier(f,k));
        }
        textLines.add('Averages use at least three recorded values in the preceding six days.');
        if(f.dailyXP!=null)textLines.add('Daily XP  '+String.valueOf(f.dailyXP));
        for(Integer i=0;i<3;i++){
            textLines.add('');
            textLines.add(headings()[i]);
            textLines.add(lines[i]);
        }
        textLines.add('');
        textLines.add('One day at a time.');
        return String.join(textLines,'\n');
    }

    @TestVisible private static String html(M07CoachFacts f,List<String> lines,Boolean generated){
        String cell='padding:10px 4px;border-bottom:1px solid #dee4f1;';
        String outHtml = '<!doctype html><html lang="en"><body style="margin:0;background:#eff2fa;">'+
            '<div style="max-width:560px;margin:18px auto;font:16px/1.5 Arial,sans-serif;color:#172440;background:#ffffff;">'+
            '<div style="background:#172440;color:#ffffff;padding:22px 24px;">'+
            '<div style="letter-spacing:3px;color:#a9d6ff;font-size:13px;font-weight:bold;">MARK 07</div>'+
            '<h1 style="font-size:24px;margin:6px 0;">One day at a time.</h1>'+
            '<div style="font-size:14px;">'+String.valueOf(f.day)+' · '+originText(f,generated)+'</div></div>'+
            '<div style="padding:16px 22px 24px;">'+
            '<table style="width:100%;border-collapse:collapse;text-align:left;font-size:14px;color:#172440;">'+
            '<tr><th scope="col" style="'+cell+'">Category</th><th scope="col" style="'+cell+'">Day / 100</th>'+
            '<th scope="col" style="'+cell+'">Prior average</th></tr>';
        for(String k:M07CoachFacts.metrics()){
            if(!f.current.containsKey(k))continue;
            outHtml+='<tr><th scope="row" style="'+cell+'text-align:left;">'+k.capitalize()+'</th>'+
                '<td style="'+cell+'color:#2250b6;font-weight:bold;">'+valueText(f.current.get(k))+'</td>'+
                '<td style="'+cell+'">'+earlier(f,k)+'</td></tr>';
        }
        outHtml+='</table><p style="color:#485978;font-size:13px;">Averages use at least three recorded values in the preceding six days. Missing scores are skipped.</p>';
        if(f.dailyXP!=null)outHtml+='<p style="color:#135e51;font-weight:bold;">Daily XP &nbsp; '+String.valueOf(f.dailyXP)+'</p>';
        for(Integer i=0;i<3;i++){
            outHtml+='<h2 style="font-size:16px;color:#214b9e;margin:18px 0 3px;">'+headings()[i]+'</h2>'+
                '<p style="margin:0;">'+lines[i].escapeHtml4()+'</p>';
        }
        return outHtml+'</div></div></body></html>';
    }
}