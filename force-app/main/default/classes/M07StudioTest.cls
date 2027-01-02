@IsTest
private class M07StudioTest {
    @TestSetup static void seed(){
        insert new Mark07_Profile__c(Name='Studio',Display_Name__c='Studio',Active__c=true,External_Key__c='studio',
            User_Key__c=String.valueOf(UserInfo.getUserId()),User__c=UserInfo.getUserId(),Journey_Start_Date__c=Date.today().addDays(-15),
            V2_Start_Date__c=Date.today().addDays(-15),Total_XP__c=0,Level__c=1,Rank__c='Bronze I');
    }
    private static M07Studio.Settings prefs(){
        return (M07Studio.Settings)JSON.deserialize('{"enabled":true,"coach":false,"privateMode":true,"firstHour":9,"lastHour":21,"frequency":3,"dailyCap":2,"retention":7,"levelStep":100,"streakDays":5,"channels":{"plan":"inbox","log":"inbox"},"goals":[{"code":"START","metric":"days","target":1,"bonus":5}]}',M07Studio.Settings.class);
    }
    private static void configure(){
        RestContext.request=new RestRequest();
        RestContext.request.requestBody=Blob.valueOf(JSON.serialize(prefs()));
        M07Studio.handle(M07Api.profile(true),'PUT',null);
    }
    @IsTest static void configAndHours(){
        configure();
        Mark07_Profile__c p=M07Api.profile(false);
        System.assertEquals(100,M07Daily.context(p).rules.levelStep);
        insert new Mark07_Action__c(Profile__c=p.Id,Name='Test',External_Key__c='studio-plan',Due_Date__c=Date.today().addDays(1),Type__c='Plan');
        Datetime morning=Datetime.newInstanceGmt(Date.today(),Time.newInstance(3,30,0,0));
        M07ReminderJob.runAt(morning.addHours(-1));
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Notification']);
        Test.startTest();
        M07ReminderJob.runAt(morning);
        M07ReminderJob.runAt(morning);
        Test.stopTest();
        System.assertEquals(2,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Notification']);
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Plan']);
        System.assertNotEquals(null,M07Studio.handle(p,'GET',null));
    }
    @IsTest static void convertsLegacyChannelsWithoutChangingRewards(){
        M07Studio.Settings old=prefs();
        old.channels.put('plan','both');old.channels.put('log','push');old.channels.put('rank','off');
        RestContext.request=new RestRequest();
        RestContext.request.requestBody=Blob.valueOf(JSON.serialize(old));
        Id pid=M07Api.profile(true).Id;
        M07Studio.handle(M07Api.profile(true),'PUT',null);
        M07Studio.Settings saved=M07Studio.getSettings(pid);
        System.assertEquals('inbox',saved.channels.get('plan'));
        System.assertEquals('inbox',saved.channels.get('log'));
        System.assertEquals('off',saved.channels.get('rank'));
        System.assertEquals(100,saved.levelStep);
        System.assertEquals(5,saved.goals[0].bonus);
    }
    @IsTest static void rejectsUnsafeSettings(){
        M07Studio.Settings s=prefs();s.dailyCap=99;
        try{M07Studio.validate(s,M07Engine.defaults());System.assert(false);}catch(M07Api.ApiException expected){}
        s.dailyCap=5;s.badges=new List<Integer>{0,50,40,60,70,80,90};
        try{M07Studio.validate(s,M07Engine.defaults());System.assert(false);}catch(M07Api.ApiException expected){}
    }
    private static Map<String,Object> backup(Date dt){
        Map<String,Object> career=(Map<String,Object>)JSON.deserializeUntyped('{"office":"NA","grind":5,"topic":"DSA","sideHustle":3}');
        return new Map<String,Object>{'version'=>2,'profileKey'=>'studio','item'=>new Map<String,Object>{
            'date'=>String.valueOf(dt),'externalKey'=>'studio-history-'+String.valueOf(dt),
            'inputs'=>new Map<String,Object>{'career'=>career},'scores'=>new Map<String,Object>{'xp'=>90000}}};
    }
    @IsTest static void restoreAndReview(){
        configure();
        Mark07_Profile__c p=M07Api.profile(true);
        Date dt=Date.today().addDays(-1);
        Map<String,Object> payload=backup(dt);
        Test.startTest();
        System.assertEquals('created',M07V2Store.restoreDay(p,payload));
        System.assertEquals('skipped',M07V2Store.restoreDay(p,payload));
        M07Coach.allowForTest=true;
        M07Coach.replyForTest='KEEP=Your career score reflects effort.\nNOTICE=There are few prior days.\nNEXT=Choose a focus block.';
        RestContext.request=new RestRequest();
        RestContext.response=new RestResponse();
        RestContext.request.requestURI='/services/apexrest/mark07/v2/studio';
        RestContext.request.httpMethod='POST';
        RestContext.request.addParameter('op','generate');
        RestContext.request.requestBody=Blob.valueOf(JSON.serialize(new Map<String,Object>{'date'=>String.valueOf(dt)}));
        M07V2Api.handlePost();
        System.assertEquals(200,RestContext.response.statusCode);
        System.assert(RestContext.response.responseBody.toString().contains('focus block'));
        M07Coach.replyForTest='invalid';
        System.assert(M07Studio.generate(p.Id,dt).contains('focus block'));
        Test.stopTest();
        Mark07_History__c h=Database.query('SELECT '+M07Archive.FIELDS+' FROM Mark07_History__c LIMIT 1');
        System.assert(h.AI_Summary__c.contains('focus block'));
        System.assert(h.Daily_XP__c<90000);
        System.assert(h.Achievements_JSON__c.contains('GOAL_START'));
        System.assert(M07Archive.encode(h).Detail__c.contains('focus block'));
    }
    @IsTest static void oldDateAndOwner(){
        Mark07_Profile__c p=M07Api.profile(true);
        Map<String,Object> payload=backup(Date.today().addDays(-8));
        payload.put('profileKey','different');
        try{M07V2Store.restoreDay(p,payload);System.assert(false);}catch(M07Api.ApiException expected){}
        payload.put('profileKey','studio');
        System.assertEquals('created',M07V2Store.restoreDay(p,payload));
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Daily__c]);
    }
}
