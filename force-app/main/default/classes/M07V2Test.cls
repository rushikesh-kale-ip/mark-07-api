@IsTest
private class M07V2Test {
    @TestSetup static void seed(){
        Mark07_Profile__c p=new Mark07_Profile__c(Name='MARK 07',Display_Name__c='V2 Test',Active__c=true,External_Key__c='v2-test',User_Key__c=String.valueOf(UserInfo.getUserId()),User__c=UserInfo.getUserId(),Journey_Start_Date__c=Date.today().addDays(-40),Total_XP__c=0,Rank__c='Bronze I',Level__c=1,Opening_Balance__c=-200000,Savings_Goal__c=300000);
        insert p;
        insert new Mark07_Action__c(Name='AI',Profile__c=p.Id,External_Key__c='v2-test-skill',Type__c='Skill',Category__c='CAREER',Skill_Status__c='Active',Active__c=true,Input_Type__c='Minutes');
        insert new Mark07_Action__c(Name='Submit work',Profile__c=p.Id,External_Key__c='v2-test-task',Priority__c='P1',Status__c='Open',Obstacle__c='Review');
    }
    private static Map<String,Object> jsonMap(String valueText){return (Map<String,Object>)JSON.deserializeUntyped(valueText);}
    private static Map<String,Object> health(){
        return jsonMap('{"dayType":"Normal","sleepQuality":5,"bedtime":"23:00","wakeTime":"07:00","morningEnergy":5,"skin":5,"hair":5,"body":5,"oral":5,"badFood":5,"goodFood":5,"water":5,"gym":5,"pranayama":5,"yoga":"NA","surya":"NA","cardio":3,"meditation":5,"outdoor":"Yes"}');
    }
    private static Map<String,Object> career(){return jsonMap('{"office":"NA","grind":5,"topic":"DSA","sideHustle":3}');}
    private static Map<String,Object> mental(){return jsonMap('{"emotions":["Peace","Anxiety"],"emotionIntensity":5,"patterns":[],"behaviours":[],"description":"Private journal","goodFeeling":5,"badFeeling":3}');}
    private static Map<String,Object> reflection(){return jsonMap('{"dayMode":"Grind and Burnout","friction":["Overcommitted"],"thoughts":"First journal","next":"Next day plan","effort":100,"outcome":20,"reaction":5}');}
    private static Map<String,Object> wellness(){return jsonMap('{"creative":5,"learning":5,"skill":"v2-test-skill","entertainment":5,"spiritual":5,"mpds":5,"switching":5,"timeManagement":5,"spontaneous":"No"}');}
    private static Map<String,Object> request(Date dt,String section,Map<String,Object> values,Integer rev,String reqId){return new Map<String,Object>{'date'=>String.valueOf(dt),'section'=>section,'values'=>values,'expectedRevision'=>rev,'requestId'=>reqId};}
    private static Map<String,Object> callApi(String uri,String verb,Object payload,Map<String,String> params,Integer expected){
        RestRequest req=new RestRequest();req.requestURI='/services/apexrest/mark07/v2/'+uri;req.httpMethod=verb;
        if(payload!=null)req.requestBody=Blob.valueOf(JSON.serialize(payload));
        if(params!=null)for(String name:params.keySet())req.addParameter(name,params.get(name));
        RestContext.request=req;RestContext.response=new RestResponse();
        // The fake archive must not conceal a write-path read.
        M07Archive.forbidRead=verb!='GET';
        try{
            if(verb=='GET')M07V2Api.handleGet();else if(verb=='PUT')M07V2Api.handlePut();else M07V2Api.handlePost();
        }finally{M07Archive.forbidRead=false;}
        String body=RestContext.response.responseBody.toString();System.assertEquals(expected,RestContext.response.statusCode,body);
        Map<String,Object> envelope=jsonMap(body);System.assertEquals(expected==200,envelope.get('ok'));
        return expected==200?(Map<String,Object>)envelope.get('data'):envelope;
    }
    private static void near(Decimal expected,Decimal actual){System.assertEquals(expected,actual.setScale(2));}
    @IsTest static void scoreFixtures(){
        Map<String,Object> h=health();Map<String,Object> c=career();
        Map<String,Object> inputs=new Map<String,Object>{'health'=>h,'career'=>c,'mental'=>mental(),'wellness'=>wellness(),'reflection'=>reflection()};
        M07V2Engine.Result result=M07V2Engine.calculate(inputs,3);
        near(100,result.scores.get('sleep'));near(92.31,result.scores.get('activity'));near(80,result.scores.get('career'));
        near(62.5,result.scores.get('happiness'));near(100,result.scores.get('control'));
        System.assert(result.xp<=100);System.assertEquals(5,result.skillXP.get('v2-test-skill'));
        h.put('bedtime','00:00');result=M07V2Engine.calculate(inputs,0);
        near(85,result.scores.get('sleep'));System.assert(result.scores.get('recovery')<100);
        h.put('sleepQuality',1);h.remove('bedtime');h.remove('wakeTime');result=M07V2Engine.calculate(inputs,0);near(0,result.scores.get('sleep'));
        System.assertEquals(25,result.categoryXP.get('HEALTH'),'No extra XP for a harder workout or more sleep');
        result=M07V2Engine.calculate(new Map<String,Object>{'health'=>jsonMap('{"sleepQuality":5}')},0);
        System.assertEquals(0,result.xp);System.assertEquals(null,result.scores.get('sleep'));
    }
    @IsTest static void mergeRetryAndRevision(){
        Date dt=Date.today();Map<String,Object> req=request(dt,'career',career(),0,'one');
        Test.startTest();
        callApi('daily','PUT',req,null,200);
        Decimal first=[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c;
        callApi('daily','PUT',req,null,200);
        System.assertEquals(first,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
        callApi('daily','PUT',request(dt,'health',health(),0,'stale'),null,409);
        Map<String,Object> snapshot=callApi('daily','PUT',request(dt,'health',health(),1,'two'),null,200);
        System.assert(M07V2Inputs.objectMap(snapshot.get('inputs')).containsKey('career'));
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_History__c]);System.assertEquals(1,[SELECT COUNT() FROM Mark07_Daily__c]);
        System.assertEquals(2,[SELECT Revision__c FROM Mark07_History__c LIMIT 1].Revision__c);
    }
    @IsTest static void afterWorkingDeletion(){
        Date dt=Date.today();Test.startTest();
        callApi('daily','PUT',request(dt,'reflection',reflection(),0,'journal'),null,200);
        delete [SELECT Id FROM Mark07_Daily__c];
        Map<String,Object> snapshot=callApi('history','GET',null,new Map<String,String>{'date'=>String.valueOf(dt)},200);
        System.assert(JSON.serialize(snapshot).contains('First journal'));
        snapshot=callApi('daily','PUT',request(dt,'mental',mental(),1,'mental'),null,200);
        System.assert(JSON.serialize(snapshot).contains('First journal'));System.assert(JSON.serialize(snapshot).contains('Private journal'));
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_History__c]);System.assertEquals(1,[SELECT COUNT() FROM Mark07_Daily__c]);
        System.assertEquals(20,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
    }
    @IsTest static void taskHistoryAndXP(){
        Test.startTest();
        Map<String,Object> snapshot=callApi('tasks/v2-test-task/complete','POST',null,null,200);
        System.assert(JSON.serialize(snapshot).contains('Submit work'));System.assert(JSON.serialize(snapshot).contains('Review'));
        callApi('tasks/v2-test-task/complete','POST',null,null,200);
        Test.stopTest();
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_Action__c WHERE Type__c='Task']);
        System.assertEquals(5,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_History__c]);
    }
    @IsTest static void financeAndValidation(){
        Date dt=Date.today().addDays(-2);
        Test.startTest();
        callApi('daily','PUT',request(dt,'finance',jsonMap('{"saved":30000,"impulse":1}'),0,'finance'),null,200);
        Map<String,Object> data=callApi('finance','GET',null,new Map<String,String>{'from'=>String.valueOf(dt),'to'=>String.valueOf(Date.today())},200);
        System.assertEquals(3,((List<Object>)data.get('items')).size());
        callApi('daily','PUT',request(dt,'finance',jsonMap('{"saved":30000,"impulse":2}'),1,'bad'),null,400);
        callApi('daily','PUT',request(dt,'finance',jsonMap('{"saved":60000,"impulse":1}'),1,'correct'),null,200);
        Test.stopTest();
        System.assertEquals(60000,[SELECT Saved_Amount__c FROM Mark07_History__c LIMIT 1].Saved_Amount__c);
        System.assertEquals(0,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
    }
    @IsTest static void rejectForeignTaskAndClientScores(){
        Mark07_Profile__c other=new Mark07_Profile__c(Name='Other',External_Key__c='v2-other',Active__c=false,User_Key__c='other',User__c=UserInfo.getUserId());
        insert other;
        insert new Mark07_Action__c(Name='Other private',Profile__c=other.Id,External_Key__c='v2-other-task',Priority__c='P2',Status__c='Open');
        Test.startTest();
        callApi('tasks/v2-other-task/complete','POST',null,null,400);
        callApi('daily','PUT',request(Date.today(),'health',jsonMap('{"xp":100}'),0,'invalid'),null,400);
        Test.stopTest();
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_History__c]);
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_Action__c WHERE External_Key__c='v2-other-task']);
        System.assertEquals(null,[SELECT V2_Start_Date__c FROM Mark07_Profile__c WHERE Active__c=true LIMIT 1].V2_Start_Date__c);
    }
    @IsTest static void overviewAndBackup(){
        Test.startTest();
        callApi('daily','PUT',request(Date.today(),'wellness',wellness(),0,'skill'),null,200);
        Map<String,Object> overview=callApi('dashboard','GET',null,null,200);System.assert(overview.containsKey('averages'));
        callApi('rewards','GET',null,null,200);
        Map<String,Object> data=callApi('backup/history','GET',null,null,200);
        System.assertEquals(1,((List<Object>)data.get('items')).size());
        callApi('progress','GET',null,new Map<String,String>{'metric'=>'wellness.learning'},200);
        Test.stopTest();
    }
    @IsTest static void periodAndEditWindow(){
        Date today=Date.today();
        Test.startTest();
        callApi('daily','PUT',request(today.addDays(-5),'health',health(),0,'locked'),null,400);
        Map<String,Object> saved=callApi('daily','PUT',request(today.addDays(-4),'health',health(),0,'allowed'),null,200);
        System.assertNotEquals(null,saved.get('healthMix'));
        callApi('dashboard','GET',null,new Map<String,String>{'days'=>'31'},400);
        Map<String,Object> summary=callApi('dashboard','GET',null,new Map<String,String>{'days'=>'7'},200);
        System.assertEquals('7',String.valueOf(summary.get('periodDays')));
        System.assertNotEquals(null,((Map<String,Object>)summary.get('averages')).get('health'));
        System.assertEquals(0,((Map<String,Object>)summary.get('badges')).size());
        Test.stopTest();
    }
    @IsTest static void timeLogAndDeletedTask(){
        Date dt=Date.today();
        String note='&&06&&Morning work&&09&&';
        Map<String,Object> body=request(dt,'timeLog',new Map<String,Object>{'text'=>note},0,'time-log');
        Test.startTest();
        Map<String,Object> saved=callApi('daily','PUT',body,null,200);
        System.assertEquals(note,[SELECT Time_Log__c FROM Mark07_Daily__c LIMIT 1].Time_Log__c);
        System.assertEquals(0,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
        callApi('daily','PUT',request(dt,'timeLog',new Map<String,Object>{'text'=>'&&06&&Bad&&12&&'},1,'bad-log'),null,400);
        callApi('tasks/v2-test-task/delete','POST',null,null,200);
        Test.stopTest();
        delete [SELECT Id FROM Mark07_Daily__c];
        Map<String,Object> history=callApi('history','GET',null,new Map<String,String>{'date'=>String.valueOf(dt)},200);
        System.assertEquals(note,M07V2Inputs.section(M07V2Inputs.objectMap(history.get('inputs')),'timeLog').get('text'));
        System.assertEquals(true,M07V2Inputs.objectMap(((List<Object>)history.get('completedTasks'))[0]).get('deleted'));
        System.assertEquals(0,[SELECT Total_XP__c FROM Mark07_Profile__c LIMIT 1].Total_XP__c);
    }
    @IsTest static void timeLogDirectEditAndArchive(){
        Date dt=Date.today();
        Test.startTest();
        callApi('daily','PUT',request(dt,'timeLog',new Map<String,Object>{'text'=>'&&06&&First&&09&&'},0,'log-direct'),null,200);
        Mark07_Daily__c day=[SELECT Id,Time_Log__c FROM Mark07_Daily__c LIMIT 1];
        day.Time_Log__c='&&06&&Updated&&09&&';
        update day;
        Mark07_History__c snapshot=Database.query('SELECT '+M07Archive.FIELDS+' FROM Mark07_History__c LIMIT 1');
        Mark07_Archive__b encoded=M07Archive.encode(snapshot);
        System.assert(encoded.Inputs__c.contains('Updated'));
        System.assertEquals(2,snapshot.Revision__c);
        Test.stopTest();
    }
}
