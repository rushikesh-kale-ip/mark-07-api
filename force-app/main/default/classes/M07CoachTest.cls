@IsTest
private class M07CoachTest {
    private static String ok(){
        return 'KEEP=You recorded a strong health score.\nNOTICE=Career is below the earlier average.\nNEXT=Choose a task before opening your inbox.';
    }
    @IsTest static void projectsOnlyApprovedScores(){
        Map<String,Decimal> actual=M07CoachFacts.project(
            '{"scores":{"health":0,"mental":42,"wellness":114,"control":68,"economic":80,"life":99},'+
            '"finalized":{"health":true,"mental":false,"wellness":true,"reflection":true,"finance":true},'+
            '"series":{"skillLabel":"private content"},"explanation":{"other":"ignore this"}}');
        System.assertEquals(2,actual.size());
        System.assertEquals(0,actual.get('health'));
        System.assertEquals(68,actual.get('control'));
        System.assert(M07CoachFacts.project(null).isEmpty());
        System.assert(M07CoachFacts.project('{}').isEmpty());
        try{
            M07CoachFacts.project('invalid');
            System.assert(false,'Invalid JSON accepted');
        } catch(M07CoachFacts.FactsException e){System.assert(e.getMessage().startsWith('M07_SCORE_FORMAT'));}
    }
    @IsTest static void averagesOmitMissingDays(){
        M07CoachFacts f=M07CoachFacts.example();
        System.assertEquals(74,f.priorMean.get('health'));
        System.assertEquals(70,f.priorMean.get('career'));
        System.assertEquals(1,f.priorCount.get('wellness'));
        System.assertEquals(0,f.priorCount.get('control'));
        System.assert(!f.priorMean.containsKey('wellness'));
        System.assert(f.prompt().startsWith('MARK07_REVIEW'));
        System.assert(!f.prompt().contains(UserInfo.getUserId()));
        Date d=Date.today();
        f=M07CoachFacts.summarize(d,0,new Map<Date,Map<String,Decimal>>{
            d=>new Map<String,Decimal>{'mental'=>0},
            d.addDays(-1)=>new Map<String,Decimal>{'mental'=>0},
            d.addDays(-3)=>new Map<String,Decimal>{'mental'=>60},
            d.addDays(-6)=>new Map<String,Decimal>{'mental'=>90},
            d.addDays(-7)=>new Map<String,Decimal>{'mental'=>100}
        },false);
        System.assertEquals(50,f.priorMean.get('mental'));
        System.assertEquals(0,f.dailyXP);
        try{
            M07CoachFacts.summarize(d,null,new Map<Date,Map<String,Decimal>>(),false);
            System.assert(false,'Empty day accepted');
        } catch(M07CoachFacts.FactsException e){System.assert(e.getMessage().startsWith('M07_NO_SCORES'));}
    }
    @IsTest static void restricted(){
        M07Coach.allowForTest=false;
        try{
            M07Coach.emailCheck();
            System.assert(false,'Permission check missing');
        } catch(M07Coach.CoachException e){System.assert(e.getMessage().startsWith('M07_ACCESS'));}
        M07Coach.allowForTest=true;
        try{
            M07Coach.sendMyDay(Date.today().addDays(1));
            System.assert(false,'Future date accepted');
        }catch(M07CoachFacts.FactsException e){System.assert(e.getMessage().startsWith('M07_DATE'));}
        System.assertEquals(0,Limits.getEmailInvocations());
    }
    @IsTest static void previewAndEmail(){
        M07Coach.allowForTest=true;
        M07Coach.replyForTest=JSON.serialize(new Map<String,String>{'type'=>'Text','message'=>ok()});
        System.assert(M07Coach.previewSample().contains('Choose a task'));
        System.assertEquals(0,Limits.getEmailInvocations());
        M07Coach.sendSample();
        System.assertEquals(UserInfo.getUserId(),M07CoachEmail.testRecipient);
        System.assertEquals(1,Limits.getEmailInvocations());
        M07Coach.replyForTest=null;
        M07Coach.emailCheck();
        System.assertEquals(2,Limits.getEmailInvocations());
        M07CoachEmail.simulateFailure=true;
        try{
            M07Coach.emailCheck();
            System.assert(false,'Failed email was accepted');
        }catch(M07CoachEmail.MailException e){System.assert(e.getMessage().startsWith('M07_MAIL'));}
    }
    @IsTest static void outputValidation(){
        M07Coach.allowForTest=true;
        System.assertEquals(3,M07Coach.parseReply(ok()).size());
        System.assertEquals(3,M07Coach.parseReply(new Map<String,Object>{'message'=>ok()}).size());
        for(String raw:new List<String>{null,'{}','{invalid','REVIEW_UNAVAILABLE','KEEP=one line only',
            ok()+'\nEXTRA=ignored',ok()+' https://example.invalid',ok()+' <img>',ok()+' 99',
            JSON.serialize(new Map<String,String>{'type'=>'Error','message'=>ok()})}){
            M07Coach.replyForTest=raw;
            try{
                M07Coach.sendSample();
                System.assert(false,'Unsafe text accepted');
            }catch(M07Coach.CoachException e){System.assert(e.getMessage().startsWith('M07_FORMAT'));}
        }
        System.assertEquals(0,Limits.getEmailInvocations());
    }
    @IsTest static void noPilotData(){
        // No object package required. In an empty test org the read must stop before AI or mail.
        M07Coach.allowForTest=true;
        try{
            M07Coach.sendMyDay(Date.today());
            System.assert(false,'Unexpected cross-profile data');
        }catch(M07CoachFacts.FactsException e){
            System.assert(e.getMessage().startsWith('M07_PROFILE'));
        }catch(QueryException e){
            System.assert(!String.isBlank(e.getMessage()));
        }
        System.assertEquals(0,Limits.getEmailInvocations());
    }
    @IsTest static void bothFormats(){
        M07CoachFacts f=M07CoachFacts.example();
        List<String> lines=new List<String>{'Test & learn','<script>bad()</script>','Start small.'};
        String rendered=M07CoachEmail.html(f,lines,true);
        System.assert(rendered.contains('Test &amp; learn'));
        System.assert(!rendered.contains('<script>'));
        System.assert(rendered.contains('74.0 (3 days)'));
        System.assert(rendered.contains('Too few days'));
        System.assert(M07CoachEmail.plain(f,lines,false).contains('Email check'));
    }
}