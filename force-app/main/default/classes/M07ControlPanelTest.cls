@IsTest
private class M07ControlPanelTest {
    @TestSetup static void seed(){
        String day=String.valueOf(Date.today());
        insert new Mark07_Profile__c(Name='Control panel test',External_Key__c='control-panel-test',
            User_Key__c=String.valueOf(UserInfo.getUserId()),User__c=UserInfo.getUserId(),Active__c=true,
            Journey_Start_Date__c=Date.today(),V2_Start_Date__c=Date.today(),Archive_Index_JSON__c='[]',
            Push_Token__c='monitor-secret-device',Delivery_Log__c=JSON.serialize(new List<Map<String,Object>>{
                new Map<String,Object>{'key'=>'private-receipt-key','day'=>day,'kind'=>'log',
                    'push'=>'ACCEPTED','telegram'=>'ACCEPTED','attempts'=>1}
            }));
    }
    @IsTest static void refreshDoesNotSendOrWrite(){
        M07Storage.allowForTest=true;
        Id pid=M07Api.profile(false).Id;
        insert new Mark07_History__c(Profile__c=pid,Record_Date__c=Date.today(),
            External_Key__c='control-panel-day',Revision__c=1,Daily_XP__c=0,Finalized__c=false,
            AI_Summary__c='Private saved coaching message');
        Test.startTest();
        Integer calloutsBefore=Limits.getCallouts();
        Integer dmlBefore=Limits.getDmlStatements();
        Map<String,Object> result=M07Storage.monitor();
        System.assertEquals(calloutsBefore,Limits.getCallouts(),'Refresh must not invoke external services');
        System.assertEquals(dmlBefore,Limits.getDmlStatements(),'Refresh must be read-only');
        System.assertEquals(true,result.get('deviceRegistered'));
        System.assertEquals(Date.today(),result.get('lastPushAccepted'));
        System.assertEquals(Date.today(),result.get('lastTelegramAccepted'));
        System.assertEquals(Date.today(),result.get('lastReviewDay'));
        String payload=JSON.serialize(result);
        System.assert(!payload.contains('monitor-secret-device'));
        System.assert(!payload.contains('private-receipt-key'));
        System.assert(!payload.contains('Private saved coaching message'));
        Test.stopTest();
    }
    private class ProviderMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request){
            HttpResponse response=new HttpResponse();
            response.setStatusCode(200);
            response.setBody(request.getEndpoint().contains('M07_Telegram')?'{"ok":true}':'{"name":"accepted"}');
            return response;
        }
    }
    @IsTest static void manualProbes(){
        M07Storage.allowForTest=true;
        Test.setMock(HttpCalloutMock.class,new ProviderMock());
        M07Coach.allowForTest=true;
        M07Coach.replyForTest='KEEP=You recorded a health score.\nNOTICE=Several earlier days are missing.\nNEXT=Prepare for tomorrow.';
        Test.startTest();
        System.assertEquals(true,M07Storage.probe('telegram').get('accepted'));
        System.assertEquals(true,M07Storage.probe('push').get('accepted'));
        Map<String,Object> ai=M07Storage.probe('coach');
        System.assertEquals(true,ai.get('accepted'));
        System.assertEquals('RESPONSE_VALIDATED',ai.get('outcome'));
        System.assert(!JSON.serialize(ai).contains('You recorded a health score'));
        M07Coach.replyForTest='REVIEW_UNAVAILABLE';
        System.assertEquals(false,M07Storage.probe('coach').get('accepted'));
        System.assertEquals(false,M07Storage.probe('unknown').get('accepted'));
        System.assertEquals(0,Limits.getEmailInvocations());
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_History__c]);
        Test.stopTest();
    }
    @IsTest static void ownerGate(){
        System.assertEquals(true,M07Storage.ownerAllowed('owner','owner',true,false));
        System.assertEquals(false,M07Storage.ownerAllowed('other','owner',true,false));
        System.assertEquals(false,M07Storage.ownerAllowed('owner','owner',false,false));
        System.assertEquals(false,M07Storage.ownerAllowed('owner','owner',true,true));
        try{M07Storage.status();System.assert(false,'Expected denial');}
        catch(AuraHandledException expected){}
    }
}
