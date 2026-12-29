@IsTest
private class M07ArchiveTest {
    @TestSetup static void seed(){
        insert new Mark07_Profile__c(Name='Storage',Display_Name__c='Storage',Active__c=true,External_Key__c='storage',
            User_Key__c=String.valueOf(UserInfo.getUserId()),User__c=UserInfo.getUserId(),Journey_Start_Date__c=Date.today().addDays(-100),
            V2_Start_Date__c=Date.today().addDays(-90),Total_XP__c=0,Level__c=1,Rank__c='Bronze I');
    }
    private static Mark07_History__c makeDay(Id pid,Integer age){
        Date d=Date.today().addDays(-age);
        return new Mark07_History__c(Profile__c=pid,Record_Date__c=d,External_Key__c='storage-history-'+String.valueOf(d),
            Scores_JSON__c=JSON.serialize(new M07V2Engine.Result()),Inputs_JSON__c='{"reflection":{"journal":"Original"}}',
            Revision__c=1,Daily_XP__c=0,Finalized__c=false,Work_Logged__c=false,Work_Excluded__c=false,
            Saved_Amount__c=100,Activity_JSON__c='{"actions":[]}',Achievements_JSON__c='[]',Tasks_JSON__c='[]');
    }
    @IsTest static void mergedRange(){
        Mark07_Profile__c p=M07Api.profile(false);
        List<Mark07_Archive__b> batch=new List<Mark07_Archive__b>();
        for(Integer n=30;n<60;n++)batch.add(M07Archive.encode(makeDay(p.Id,n)));
        M07Archive.store(batch);
        Mark07_History__c live=makeDay(p.Id,30);live.Inputs_JSON__c='{}';insert live;
        List<Mark07_History__c> merged=M07Archive.mergeDays(new List<Mark07_History__c>{live},p.Id,Date.today().addDays(-59),Date.today().addDays(-30),30,'full');
        System.assertEquals(30,merged.size());System.assertEquals('{}',merged[29].Inputs_JSON__c);
        System.assertEquals(3000,new M07V2Store.Timeline(p).totalSaved);
        System.assert(JSON.serialize(M07V2Store.readDay(p,Date.today().addDays(-31))).contains('Original'));
        Map<String,Object> page=(Map<String,Object>)M07V2Store.page(p,Date.today().addDays(-59),Date.today(),null,5,null);
        System.assertEquals(Date.today().addDays(-55),page.get('nextCursor'));
    }
    @IsTest static void guardedCleanup(){
        Id pid=M07Api.profile(false).Id;
        Mark07_History__c live=makeDay(pid,30);insert live;
        System.assertEquals(1,M07Storage.archive());
        System.assertEquals(1,M07Storage.verifyArchive());
        live.Inputs_JSON__c='{"reflection":{"journal":"original"}}';update live;
        try{M07Storage.cleanHistory();System.assert(false,'Changed history must be retained');}catch(AuraHandledException expected){}
        System.assertEquals(1,M07Storage.archive());
        System.assertEquals(1,M07Storage.cleanHistory());
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_History__c]);
        System.assertEquals(1,M07Storage.restoreDay(live.Record_Date__c));
        System.assertEquals(live.Inputs_JSON__c,[SELECT Inputs_JSON__c FROM Mark07_History__c LIMIT 1].Inputs_JSON__c);
        System.assertEquals(0,M07Storage.cleanDaily());System.assertEquals(1,M07Storage.status().get('history'));
    }
    @IsTest static void directEdit(){
        Mark07_Profile__c p=M07Api.profile(false);Date d=Date.today();
        Mark07_Daily__c dayRow=new Mark07_Daily__c(Profile__c=p.Id,Record_Date__c=d,External_Key__c=M07Api.key(p,'day-'+String.valueOf(d)),
            V2_Inputs_JSON__c='{"finance":{"saved":10,"impulse":1}}');
        Test.startTest();
        insert dayRow;
        dayRow.V2_Inputs_JSON__c='{"finance":{"saved":20,"impulse":1}}';
        update dayRow;
        Test.stopTest();
        System.assertEquals(20,[SELECT Cumulative_Savings__c FROM Mark07_Profile__c LIMIT 1].Cumulative_Savings__c);
        System.assertEquals(2,[SELECT Revision__c FROM Mark07_History__c LIMIT 1].Revision__c);
    }
    @IsTest static void independentChanges(){
        Id pid=M07Api.profile(false).Id;
        insert new Mark07_Action__c(Name='Study',Type__c='Goal',External_Key__c='goal',Profile__c=pid);
        insert new Mark07_Knowledge__c(Name='Idea',Type__c='Sticky Note',Content__c='Remember',External_Key__c='note',Profile__c=pid);
        Mark07_History__c h=[SELECT Activity_JSON__c,Daily_XP__c FROM Mark07_History__c LIMIT 1];
        System.assert(h.Activity_JSON__c.contains('Study')&&h.Activity_JSON__c.contains('Remember'));
        System.assertEquals(0,h.Daily_XP__c);
    }
    @IsTest static void scheduledCopyLeavesHistory(){
        Id pid=M07Api.profile(false).Id;
        Mark07_History__c h=makeDay(pid,31);
        insert h;
        new M07ArchiveJob(null).execute(null);
        System.assertEquals(1,M07Storage.verifyArchive());
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_History__c]);
    }
}
