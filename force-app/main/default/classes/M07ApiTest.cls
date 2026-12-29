@IsTest
private class M07ApiTest {
    @TestSetup static void setup(){
        Mark07_Profile__c p=new Mark07_Profile__c(Name='MARK 07',Display_Name__c='Test',Active__c=true,External_Key__c='backend-test',User_Key__c=String.valueOf(UserInfo.getUserId()),User__c=UserInfo.getUserId(),Journey_Start_Date__c=Date.today().addDays(-10),Total_XP__c=0,Rank__c='Bronze I',Level__c=1);
        insert p;
        insert new Mark07_Action__c(Name='Practice',Profile__c=p.Id,External_Key__c='backend-test-skill-ai',Type__c='Skill',Category__c='CAREER',Skill_Status__c='Active',Active__c=true,Input_Type__c='Minutes');
        insert new Mark07_Action__c(Name='Reflection',Profile__c=p.Id,External_Key__c='backend-test-tag',Type__c='Reflection Tag',Active__c=true);
        insert new Mark07_Action__c(Name='Task',Profile__c=p.Id,External_Key__c='backend-test-task',Priority__c='P1',Status__c='Open');
    }
    private static Map<String,Object> callApi(String route,String verb,Object payload,Integer expected){
        RestRequest req=new RestRequest();
        req.requestURI='/services/apexrest/mark07/v1/'+route;req.httpMethod=verb;
        if(payload!=null)req.requestBody=Blob.valueOf(JSON.serialize(payload));
        RestContext.request=req;RestContext.response=new RestResponse();
        String module=route.split('/')[0];
        if(module=='dashboard')M07DashboardApi.getDashboard();
        else if(module=='daily'){if(verb=='GET')M07DailyApi.handleGet();else M07DailyApi.handlePut();}
        else if(module=='actions'){if(verb=='GET')M07ActionsApi.handleGet();else if(verb=='POST')M07ActionsApi.handlePost();else if(verb=='PATCH')M07ActionsApi.handlePatch();else M07ActionsApi.handleDelete();}
        else if(module=='tasks'){if(verb=='GET')M07TasksApi.handleGet();else if(verb=='POST')M07TasksApi.handlePost();else if(verb=='PATCH')M07TasksApi.handlePatch();else M07TasksApi.handleDelete();}
        else if(module=='skills'){if(verb=='GET')M07SkillsApi.handleGet();else if(verb=='POST')M07SkillsApi.handlePost();else M07SkillsApi.handlePatch();}
        else if(module=='config'){if(verb=='GET')M07ConfigApi.handleGet();else M07ConfigApi.handlePatch();}
        else if(module=='knowledge'){if(verb=='GET')M07KnowledgeApi.handleGet();else if(verb=='POST')M07KnowledgeApi.handlePost();else if(verb=='PATCH')M07KnowledgeApi.handlePatch();else M07KnowledgeApi.handleDelete();}
        else if(module=='phases'){if(verb=='GET')M07PhasesApi.handleGet();else if(verb=='POST')M07PhasesApi.handlePost();else M07PhasesApi.handlePatch();}
        else if(module=='profile'){if(verb=='GET')M07ProfileApi.handleGet();else M07ProfileApi.handlePatch();}
        else if(module=='calendar')M07CalendarApi.handleGet();
        else if(module=='progress')M07ProgressApi.handleGet();
        else if(module=='rewards')M07RewardsApi.handleGet();
        else if(module=='backup'){if(verb=='GET')M07BackupApi.handleGet();else M07BackupApi.handlePost();}
        String response=RestContext.response.responseBody.toString();
        System.assertEquals(expected,RestContext.response.statusCode,route+' '+response);
        Map<String,Object> envelope=(Map<String,Object>)JSON.deserializeUntyped(response);
        System.assertEquals(expected==200,envelope.get('ok'),response);
        return expected==200?(Map<String,Object>)envelope.get('data'):envelope;
    }
    private static String dateRoute(){return 'daily/'+String.valueOf(Date.today());}
    @IsTest static void dailyReconcilesAndRejectsXP(){
        Map<String,Object> input=new Map<String,Object>{'mode'=>'Recovery','ratings'=>new Map<String,Integer>{'happiness'=>4,'mpds'=>1},'journal'=>'Test reflection','tags'=>new List<String>{'backend-test-tag'},'practice'=>new Map<String,Integer>{'backend-test-skill-ai'=>30},'scheduled'=>new List<String>{'backend-test-skill-ai'}};
        Test.startTest();
        callApi(dateRoute(),'PUT',input,200);
        Decimal xp=[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c;
        System.assert(xp>0);
        callApi(dateRoute(),'PUT',input,200);
        System.assertEquals(xp,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
        callApi(dateRoute(),'PUT',new Map<String,Object>{'xp'=>10000},400);
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Daily__c]);
        System.assertEquals(xp,[SELECT Daily_XP__c FROM Mark07_Daily__c LIMIT 1].Daily_XP__c);
        System.assertEquals(1,M07Lifetime.awards(M07Api.profile(false).Id).size());
    }
    @IsTest static void completeTaskOnce(){
        Test.startTest();
        callApi('tasks/backend-test-task/complete','POST',null,200);
        Decimal xp=[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c;
        callApi('tasks/backend-test-task/complete','POST',null,200);
        Test.stopTest();
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Task']);
        System.assertEquals(xp,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
        System.assert([SELECT Tasks_JSON__c FROM Mark07_Daily__c LIMIT 1].Tasks_JSON__c.contains('backend-test-task'));
    }
    @IsTest static void catalogAndOwnership(){
        Mark07_Profile__c other=new Mark07_Profile__c(Name='Other',Active__c=false,External_Key__c='other',User_Key__c='other',User__c=UserInfo.getUserId());insert other;
        insert new Mark07_Action__c(Name='Other private',Profile__c=other.Id,External_Key__c='other-task',Priority__c='P2',Status__c='Open');
        Test.startTest();
        System.assert(!JSON.serialize(callApi('tasks','GET',null,200)).contains('other-task'));
        callApi('tasks/other-task','DELETE',null,400);
        String k=(String)callApi('tasks','POST',new Map<String,Object>{'Name'=>'New task','Priority__c'=>'P1'},200).get('key');
        callApi('tasks/'+k,'PATCH',new Map<String,Object>{'Obstacle__c'=>'Blocked','Status__c'=>'Blocked'},200);
        callApi('tasks/'+k,'DELETE',null,200);
        String learning=(String)callApi('knowledge','POST',new Map<String,Object>{'Name'=>'Learning','Content__c'=>'A note'},200).get('key');
        callApi('knowledge/'+learning,'PATCH',new Map<String,Object>{'Content__c'=>'Updated'},200);
        callApi('knowledge/'+learning,'DELETE',null,200);
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE External_Key__c='other-task']);
    }
    @IsTest static void skillsPhasesAndProfile(){
        Test.startTest();
        String k=(String)callApi('skills','POST',new Map<String,Object>{'Name'=>'Design','Category__c'=>'CREATIVITY','Skill_Status__c'=>'Future'},200).get('key');
        callApi('skills/'+k,'PATCH',new Map<String,Object>{'Skill_Status__c'=>'Active'},200);
        callApi('skills','GET',null,200);
        callApi('config/backend-test-tag','PATCH',new Map<String,Object>{'Name'=>'Thought'},200);
        callApi('config','GET',null,200);
        String phase=(String)callApi('phases','POST',new Map<String,Object>{'Name'=>'Phase','Start_Date__c'=>String.valueOf(Date.today()),'Experience__c'=>'Learning'},200).get('key');
        callApi('phases/'+phase,'PATCH',new Map<String,Object>{'Status__c'=>'Active'},200);
        callApi('phases/'+phase,'PATCH',new Map<String,Object>{'Experience__c'=>'Bad'},400);
        callApi('profile','PATCH',new Map<String,Object>{'Display_Name__c'=>'New'},200);
        callApi('profile','GET',null,200);
        callApi('phases','GET',null,200);
        Test.stopTest();
    }
    @IsTest static void readModulesAndBackup(){
        Test.startTest();
        callApi('dashboard','GET',null,200);
        callApi(dateRoute(),'GET',null,200);
        callApi('calendar','GET',null,200);
        callApi('progress','GET',null,200);
        callApi('rewards','GET',null,200);
        callApi('knowledge','GET',null,200);
        callApi('backup/export','GET',null,200);
        Map<String,Object> backup=new Map<String,Object>{'version'=>1,'entity'=>'tasks','profileKey'=>'backend-test','records'=>new List<Object>{new Map<String,Object>{'Name'=>'Restored','External_Key__c'=>'restored-task','Priority__c'=>'P2','Status__c'=>'Open'}}};
        callApi('backup/validate','POST',backup,200);
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE External_Key__c='restored-task']);
        callApi('backup/restore','POST',backup,200);
        callApi('backup/restore','POST',backup,200);
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE External_Key__c='restored-task']);
    }
    @IsTest static void actionIsolation(){
        Map<String,Object> goal=callApi('actions','POST',new Map<String,Object>{'Type__c'=>'Goal','Name'=>'Focus'},200);
        String k=(String)goal.get('key');
        callApi('tasks/'+k,'GET',null,400);
        callApi('actions/'+k,'PATCH',new Map<String,Object>{'Status__c'=>'Completed'},200);
        System.assert(JSON.serialize(callApi('actions','GET',null,200)).contains('Completed'));
        callApi('actions/'+k,'DELETE',null,200);
    }
}
