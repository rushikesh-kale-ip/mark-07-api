@IsTest
private class M07DashboardApiTest {
    private static Mark07_Profile__c makeProfile(){
        Mark07_Profile__c p=new Mark07_Profile__c(Name='Test',Display_Name__c='Test User',User__c=UserInfo.getUserId(),
            Active__c=true,External_Key__c='dash-test',User_Key__c=String.valueOf(UserInfo.getUserId()),Total_XP__c=750);
        insert p;
        return p;
    }
    private static Map<String,Object> requestData(Integer statusCode){
        RestRequest req=new RestRequest();
        req.requestUri='/services/apexrest/mark07/v1/dashboard';
        req.httpMethod='GET';req.addParameter('profileId','ignored');
        RestContext.request=req;RestContext.response=new RestResponse();
        Integer beforeCount=Limits.getDMLStatements();
        M07DashboardApi.getDashboard();
        System.assertEquals(beforeCount,Limits.getDMLStatements());
        String body=RestContext.response.responseBody.toString();
        System.assertEquals(statusCode,RestContext.response.statusCode,body);
        Map<String,Object> envelope=(Map<String,Object>)JSON.deserializeUntyped(body);
        System.assertEquals(statusCode==200,envelope.get('ok'));
        return statusCode==200?(Map<String,Object>)envelope.get('data'):envelope;
    }
    @IsTest static void noProfile(){
        System.assertEquals('PROFILE_MISSING',requestData(404).get('error'));
    }
    @IsTest static void emptyDay(){
        makeProfile();
        Map<String,Object> data=requestData(200);
        System.assertEquals(false,data.get('hasDailyRecord'));
        System.assertEquals(null,data.get('phase'));
        System.assertEquals(6,((List<Object>)data.get('characterDevelopment')).size());
        System.assertEquals(null,((Map<String,Object>)data.get('lifeScores')).get('happiness'));
        System.assertEquals('Silver',((Map<String,Object>)data.get('progression')).get('rank'));
        System.assertEquals(0,((List<Object>)data.get('activeSkills')).size());
        System.assertEquals(1,((List<Object>)data.get('insights')).size());
    }
    private static Mark07_Phase__c phaseRow(Id pid,String key,Id parentId){
        Mark07_Phase__c row=new Mark07_Phase__c(Name=key,External_Key__c=key,Start_Date__c=Date.today().addDays(-2),
            Profile__c=pid,Parent_Phase__c=parentId,Status__c='Active');
        if(Schema.SObjectType.Mark07_Phase__c.fields.getMap().containsKey('Phase_Code__c'))row.put('Phase_Code__c',key);
        insert row;
        return row;
    }
    @IsTest static void populated(){
        Id pid=makeProfile().Id;
        Id parentId=phaseRow(pid,'a-main',null).Id;
        phaseRow(pid,'z-sub',parentId);
        insert new List<Mark07_Config__c>{
            new Mark07_Config__c(Name='DSA',Profile__c=pid,External_Key__c='ds',Active__c=true,Type__c='Skill',Skill_Status__c='Active',Category__c='CAREER',Settings_JSON__c='{"targetMinutes":45}'),
            new Mark07_Config__c(Name='Future',Profile__c=pid,External_Key__c='fs',Active__c=true,Type__c='Skill',Skill_Status__c='Future',Category__c='CREATIVITY'),
            new Mark07_Config__c(Name='Health',Profile__c=pid,External_Key__c='tag',Active__c=true,Type__c='Reflection Tag')};
        insert new Mark07_Progression__c(Name='DSA progression',Profile__c=pid,External_Key__c='progress',Scope__c='Skill',Subject_Key__c='ds',Total_XP__c=25,Practice_Minutes__c=75);
        insert new List<Mark07_Knowledge__c>{
            new Mark07_Knowledge__c(Name='One',Profile__c=pid,External_Key__c='a1',Active__c=true,Type__c='Affirmation',Content__c='A small step.'),
            new Mark07_Knowledge__c(Name='Two',Profile__c=pid,External_Key__c='a2',Active__c=false,Type__c='Affirmation',Content__c='Hidden')};
        insert new List<Mark07_Task__c>{
            new Mark07_Task__c(Name='Second',Profile__c=pid,External_Key__c='t2',Priority__c='P2',Status__c='Open'),
            new Mark07_Task__c(Name='First',Profile__c=pid,External_Key__c='t1',Priority__c='P1',Status__c='Blocked',Obstacle__c='Waiting')};
        insert new Mark07_Notification__c(Profile__c=pid,External_Key__c='n1',Title__c='Test',Type__c='Suggestion');
        List<Mark07_Daily__c> days=new List<Mark07_Daily__c>();
        for(Integer i=0;i<5;i++){
            M07Engine.Result snap=new M07Engine.Result();snap.recorded=true;
            snap.scores.put('ECONOMIC',75);snap.scores.put('SPIRITUALITY',90);
            days.add(new Mark07_Daily__c(Profile__c=pid,External_Key__c='day-'+i,Record_Date__c=Date.today().addDays(-i),
                Health_Score__c=100-i*15,Happiness_Score__c=75,Daily_XP__c=50,
                Inputs_JSON__c='{"ratings":{"anxiety":2},"feeling":"Good"}',Scores_JSON__c=JSON.serialize(snap),
                Tags_JSON__c='["tag"]',Insights_JSON__c='{"seen":[]}',Journal__c=i==0?'Today':'Past private note'));
        }
        insert days;
        Test.startTest();
        Map<String,Object> data=requestData(200);
        Test.stopTest();
        System.assertEquals('z-sub',((Map<String,Object>)data.get('phase')).get('key'));
        System.assertEquals(true,data.get('hasDailyRecord'));
        System.assertEquals(1,((List<Object>)data.get('affirmations')).size());
        System.assertEquals(1,((List<Object>)data.get('reflectionTags')).size());
        List<Object> skills=(List<Object>)data.get('activeSkills');
        System.assertEquals(1,skills.size());
        System.assertEquals(25,((Map<String,Object>)skills[0]).get('xp'));
        List<Object> tasks=(List<Object>)data.get('tasks');
        System.assertEquals('P1',((Map<String,Object>)tasks[0]).get('priority'));
        System.assertEquals('Today',((Map<String,Object>)data.get('reflection')).get('journal'));
        System.assertEquals(2,((Map<String,Object>)data.get('lifeScores')).get('anxiety'));
        System.assertEquals(1,data.get('unreadCount'));
        System.assert(JSON.serialize(data.get('insights')).contains('Improvement'));
        System.assert(!JSON.serialize(data).contains('Past private note'));
    }
    @IsTest static void otherProfileExcluded(){
        makeProfile();
        Mark07_Profile__c other=new Mark07_Profile__c(Name='Other',User__c=UserInfo.getUserId(),Active__c=false,External_Key__c='other',User_Key__c='other-key');
        insert other;
        insert new Mark07_Daily__c(Profile__c=other.Id,External_Key__c='other-day',Record_Date__c=Date.today(),Journal__c='Private second profile');
        Map<String,Object> data=requestData(200);
        System.assertEquals(false,data.get('hasDailyRecord'));
        System.assert(!JSON.serialize(data).contains('Private second profile'));
    }
    @IsTest static void invalidData(){
        Id pid=makeProfile().Id;
        insert new Mark07_Daily__c(Profile__c=pid,External_Key__c='broken',Record_Date__c=Date.today(),Tags_JSON__c='[unclosed');
        System.assertEquals('INVALID_STORED_JSON',requestData(500).get('error'));
    }
    @IsTest static void duplicates(){
        Id pid=makeProfile().Id;
        insert new List<Mark07_Daily__c>{
            new Mark07_Daily__c(Profile__c=pid,External_Key__c='one',Record_Date__c=Date.today()),
            new Mark07_Daily__c(Profile__c=pid,External_Key__c='two',Record_Date__c=Date.today())};
        System.assertEquals('DUPLICATE_DATA',requestData(409).get('error'));
    }
}
