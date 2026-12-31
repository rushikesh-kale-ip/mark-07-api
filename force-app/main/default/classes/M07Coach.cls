// Manual checks and opt-in scheduled review. No generation on read or save.
public with sharing class M07Coach {
    public class CoachException extends Exception {}
    private static final String AGENT_NAME = 'M07_Daily_Coach';
    @TestVisible private static Boolean allowForTest;
    @TestVisible private static String replyForTest;

    public static void requireAccess(){
        Boolean allowed = Test.isRunningTest() ? allowForTest : FeatureManagement.checkPermission('M07_Use_Coach');
        if(allowed!=true) throw new CoachException('M07_ACCESS: assign MARK_07_Coach to the running user.');
    }

    // No AI or real History. Tests sender, recipient and layout independently.
    public static void emailCheck(){
        requireAccess();
        M07CoachEmail.deliver(M07CoachFacts.example(),new List<String>{
            'Your sample day includes a completed health entry.',
            'The sample career score is below the earlier average.',
            'Write down the first work task before opening your inbox.'
        },false);
    }

    public static String previewSample(){
        requireAccess();
        return String.join(review(M07CoachFacts.example()),'\n');
    }
    public static void sendSample(){
        requireAccess();
        M07CoachFacts facts = M07CoachFacts.example();
        M07CoachEmail.deliver(facts,review(facts),true);
    }
    public static void sendMyDay(Date reportDay){
        requireAccess();
        M07CoachFacts facts = M07CoachFacts.forDay(reportDay);
        M07CoachEmail.deliver(facts,review(facts),true);
    }

    private static List<String> review(M07CoachFacts facts){return invokeReview(facts.prompt());}
    public static String dailyReview(Date dt,String contextJson){
        requireAccess();
        M07CoachFacts facts=M07CoachFacts.forDay(dt);
        List<String> lines=invokeReview(facts.prompt()+'\nRecorded context: '+contextJson+
            '\nUse everyday language. Mention a specific strength and why it matters. If low morning energy and short sleep were both logged, gently acknowledge possible tiredness without diagnosing. Suggest one realistic step tied to the data.');
        return 'What went well\n'+lines[0]+'\n\nWhat to notice\n'+lines[1]+'\n\nToday’s small step\n'+lines[2];
    }
    private static List<String> invokeReview(String promptText){
        if(Test.isRunningTest()) return parseReply(replyForTest);
        Object raw;
        try {
            Invocable.Action request = Invocable.Action.createCustomAction(
                'generateAiAgentResponse',null,AGENT_NAME,'1.0.0');
            request.setInvocationParameter('userMessage',promptText);
            List<Invocable.Action.Result> answers = request.invoke();
            if(answers==null || answers.size()!=1 || !answers[0].isSuccess()){
                throw new CoachException('M07_AGENT_REJECTED: verify agent access, activation and usage limits.');
            }
            raw = answers[0].getOutputParameters().get('agentResponse');
        } catch(CoachException e){
            throw e;
        } catch(Exception e){
            throw new CoachException('M07_AGENT_CALL: check the Employee agent, action version and permissions.');
        }
         
return parseReply(raw);
    }

    // Accommodate direct text and a serialized Agent API Text envelope. Fail closed on unexpected content.
    @TestVisible private static List<String> parseReply(Object raw){
        String value;
        if(raw instanceof String) value=((String)raw).trim();
        else if(raw instanceof Map<String,Object>) value=JSON.serialize(raw);
        if(String.isBlank(value) || value.length()>8192) throw invalidReply();
        if(value.startsWith('{')){
            try {
                Map<String,Object> envelope=(Map<String,Object>)JSON.deserializeUntyped(value);
                if(envelope.get('type')!=null && envelope.get('type')!='Text') throw invalidReply();
                value=(String)envelope.get('value');
if(String.isBlank(value)){
    value=(String)envelope.get('message');
}
            } catch(Exception e){
                throw invalidReply();
            }
        }
        if(String.isBlank(value)) throw invalidReply();
        List<String> labels=new List<String>{'KEEP','NOTICE','NEXT'};
        List<String> lines=new List<String>();
        for(String line:value.replace('\r','').trim().split('\n')){
            if(String.isBlank(line))continue;
            if(lines.size()>=3)throw invalidReply();
            String prefix=labels[lines.size()]+'=';
            String clean=line.trim();
            if(!clean.startsWith(prefix))throw invalidReply();
            String sentence=clean.substring(prefix.length()).trim();
            if(sentence.length()<5 || sentence.length()>320 ||
                sentence.contains('\\') || Pattern.compile('[0-9<>@:/]|[A-Za-z]\\.[A-Za-z]|\\p{Cntrl}').matcher(sentence).find()){
                throw invalidReply();
            }
            lines.add(sentence);
        }
        if(lines.size()!=3)throw invalidReply();
        return lines;
    }
    private static CoachException invalidReply(){
        return new CoachException('M07_FORMAT: expected three short, plain coaching lines. No email was sent.');
    }
}