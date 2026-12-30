@IsTest
private class M07NotificationTest {
    @TestSetup static void seed(){
        insert new Mark07_Profile__c(Name='Notifications',Display_Name__c='Notifications',External_Key__c='notify-test',
            Active__c=true,User__c=UserInfo.getUserId(),User_Key__c=String.valueOf(UserInfo.getUserId()),
            Journey_Start_Date__c=Date.today().addDays(-5),V2_Start_Date__c=Date.today().addDays(-5),Push_Token__c='test-token');
        insert new Mark07_Action__c(Name='Appointment',Type__c='Plan',Profile__c=M07Api.profile(false).Id,External_Key__c='notify-plan',Due_Date__c=Date.today().addDays(1));
    }
    private static void context(String method,String path,Map<String,Object> body){
        RestContext.request=new RestRequest();RestContext.response=new RestResponse();
        RestContext.request.httpMethod=method;RestContext.request.requestURI='/services/apexrest/mark07/v1/'+path;
        if(body!=null)RestContext.request.requestBody=Blob.valueOf(JSON.serialize(body));
    }
    @IsTest static void plansCrud(){
        delete [SELECT Id FROM Mark07_Action__c];
        context('POST','plans/',new Map<String,Object>{'Name'=>'Appointment','Due_Date__c'=>String.valueOf(Date.today().addDays(1))});
        M07PlansApi.handlePost();System.assertEquals(200,RestContext.response.statusCode,RestContext.response.responseBody.toString());
        Mark07_Action__c row=[SELECT Id,External_Key__c,Type__c,RecordType.DeveloperName FROM Mark07_Action__c LIMIT 1];
        System.assertEquals('Plan',row.Type__c);System.assertEquals('Plan',row.RecordType.DeveloperName);
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_History__c]);
        context('PATCH','plans/'+row.External_Key__c,new Map<String,Object>{'Name'=>'Updated'});
        M07PlansApi.handlePatch();System.assertEquals(200,RestContext.response.statusCode);
        context('GET','plans/',null);M07PlansApi.handleGet();System.assert(RestContext.response.responseBody.toString().contains('Updated'));
        context('DELETE','plans/'+row.External_Key__c,null);M07PlansApi.handleDelete();System.assertEquals(200,RestContext.response.statusCode);
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c]);
    }
    private class NotifyMock implements HttpCalloutMock {
        Boolean failPush;
        NotifyMock(Boolean fail){failPush=fail;}
        public HttpResponse respond(HttpRequest r){
            HttpResponse response=new HttpResponse();
            Boolean telegram=r.getEndpoint().contains('M07_Telegram');
            response.setStatusCode(!telegram && failPush?503:200);
            response.setBody(telegram?'{"ok":true}':'{"name":"test"}');return response;
        }
    }
    @IsTest static void partialDeliveryRetainsPlan(){

        Test.setMock(HttpCalloutMock.class,new NotifyMock(true));
        Test.startTest();
        M07ReminderJob.runAt(Datetime.newInstance(Date.today(),Time.newInstance(9,0,0,0)));
        Test.stopTest();
        Mark07_Action__c row=[SELECT Settings_JSON__c FROM Mark07_Action__c WHERE Type__c='Plan' LIMIT 1];
        Map<String,Object> state=(Map<String,Object>)JSON.deserializeUntyped(row.Settings_JSON__c);
        System.assertEquals(true,state.get('telegram'));System.assertEquals(false,state.get('push'));
        System.assertEquals(true,state.get('notified'));
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Notification']);
    }
    @IsTest static void completeDeliveryDeletesPlan(){
        Test.setMock(HttpCalloutMock.class,new NotifyMock(false));
        Test.startTest();
        M07ReminderJob.runAt(Datetime.newInstance(Date.today(),Time.newInstance(9,0,0,0)));
        Test.stopTest();
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Plan']);
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Notification']);
        System.assertEquals(String.valueOf(Date.today())+'-06',[SELECT Push_Last_Slot__c FROM Mark07_Profile__c LIMIT 1].Push_Last_Slot__c);
    }
    @IsTest static void slotParserAndSettings(){
        System.assertEquals(new List<String>{'06','21','00'},M07ReminderJob.slots('&&06&&A&&09&&&&21&&B&&00&&&&00&&C&&03&&'));
        context('PUT','notifications/',new Map<String,Object>{'token'=>'device:123'});M07NotificationsApi.save();
        System.assertEquals(200,RestContext.response.statusCode);
        context('GET','notifications/',null);M07NotificationsApi.status();System.assert(!RestContext.response.responseBody.toString().contains('device:123'));
        context('DELETE','notifications/',null);M07NotificationsApi.disable();
        System.assertEquals(null,[SELECT Push_Token__c FROM Mark07_Profile__c LIMIT 1].Push_Token__c);
    }
    @IsTest static void unreadInboxAndRead(){
        Id pid=M07Api.profile(false).Id;
        Mark07_Action__c notice=new Mark07_Action__c(Profile__c=pid,Name='Unread',Type__c='Notification',External_Key__c='notice-test');
        insert notice;
        context('GET','notifications/inbox',null);M07NotificationsApi.status();
        System.assertEquals(200,RestContext.response.statusCode);
        System.assert(RestContext.response.responseBody.toString().contains('Unread'));
        context('DELETE','notifications/inbox/'+notice.Id,null);M07NotificationsApi.disable();
        System.assertEquals(200,RestContext.response.statusCode);
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Notification']);
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Plan']);
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_History__c]);
    }
    @IsTest static void inboxCountAndPrivacy(){
        Id pid=M07Api.profile(false).Id;
        context('GET','notifications/inbox',null);
        Integer beforeQueries=Limits.getQueries();
        M07NotificationsApi.status();
        System.assertEquals(200,RestContext.response.statusCode);
        System.assertEquals(2,Limits.getQueries()-beforeQueries,'Profile and inbox only for a short page');
        Map<String,Object> envelope=(Map<String,Object>)JSON.deserializeUntyped(RestContext.response.responseBody.toString());
        Map<String,Object> data=(Map<String,Object>)envelope.get('data');
        System.assertEquals(0,(Integer)data.get('count'));
        List<Mark07_Action__c> notices=new List<Mark07_Action__c>();
        for(Integer i=0;i<201;i++){
            notices.add(new Mark07_Action__c(Profile__c=pid,Name='Notice '+i,
                Type__c='Notification',External_Key__c='inbox-limit-'+i));
        }
        insert notices;
        context('GET','notifications/inbox',null);
        M07NotificationsApi.status();
        System.assertEquals(200,RestContext.response.statusCode);
        String jsonText=RestContext.response.responseBody.toString();
        System.assert(!jsonText.contains('test-token'));
        envelope=(Map<String,Object>)JSON.deserializeUntyped(jsonText);
        data=(Map<String,Object>)envelope.get('data');
        System.assertEquals(201,(Integer)data.get('count'));
        System.assertEquals(200,((List<Object>)data.get('items')).size());
        context('DELETE','notifications/inbox',null);
        M07NotificationsApi.disable();
        System.assertEquals(200,RestContext.response.statusCode);
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Notification']);
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Plan']);
        System.assertEquals('test-token',[SELECT Push_Token__c FROM Mark07_Profile__c WHERE Id=:pid].Push_Token__c);
    }
    @IsTest static void inboxNeverDeletesPlan(){
        Id planId=[SELECT Id FROM Mark07_Action__c WHERE Type__c='Plan' LIMIT 1].Id;
        context('DELETE','notifications/inbox/'+planId,null);
        M07NotificationsApi.disable();
        System.assertEquals(200,RestContext.response.statusCode);
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE Id=:planId]);
        System.assertEquals('test-token',[SELECT Push_Token__c FROM Mark07_Profile__c LIMIT 1].Push_Token__c);
    }
    @IsTest static void onlyEligiblePlans(){
        Test.setMock(HttpCalloutMock.class,new NotifyMock(false));
        Test.startTest();
        M07ReminderJob.runAt(Datetime.newInstance(Date.today().addDays(-1),Time.newInstance(9,0,0,0)));
        Test.stopTest();
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Notification']);
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Plan']);
    }
    @IsTest static void readNoticeDoesNotReappearOnRetry(){
        Mark07_Action__c plan=[SELECT Id FROM Mark07_Action__c WHERE Type__c='Plan' LIMIT 1];
        plan.Settings_JSON__c='{"telegram":true,"push":false,"notified":true}';
        update plan;
        Test.setMock(HttpCalloutMock.class,new NotifyMock(false));
        Test.startTest();
        M07ReminderJob.runAt(Datetime.newInstance(Date.today(),Time.newInstance(12,0,0,0)));
        Test.stopTest();
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c]);
    }
    @IsTest
static void testPushDiagnostic() {
    context('POST', 'notifications/', null);

    Test.startTest();
    Test.setMock(HttpCalloutMock.class, new NotifyMock(true));
    M07NotificationsApi.testPush();
    Test.stopTest();

    String response = RestContext.response.responseBody.toString();

    System.assertEquals(
        400, RestContext.response.statusCode, response
    );

    System.assert(
        response.contains('FIREBASE_HTTP_503'), response
    );
}
    @IsTest static void logoutEndpoint(){
        context('POST','logout/',null);
        Test.setMock(HttpCalloutMock.class,new NotifyMock(false));
        M07LogoutApi.revoke();System.assertEquals(200,RestContext.response.statusCode);
    }
}
