@IsTest
private class M07ArchiveTest {
    @TestSetup static void seed(){
        insert new Mark07_Profile__c(Name='Storage',Display_Name__c='Storage',Active__c=true,External_Key__c='storage',
            User_Key__c=String.valueOf(UserInfo.getUserId()),User__c=UserInfo.getUserId(),Journey_Start_Date__c=Date.today().addDays(-100),
            V2_Start_Date__c=Date.today().addDays(-90),Archive_Index_JSON__c='[]',Total_XP__c=0,Level__c=1,Rank__c='Bronze I');
    }
    private static Mark07_History__c makeDay(Id pid,Integer age){
        Date d=Date.today().addDays(-age);
        return new Mark07_History__c(Profile__c=pid,Record_Date__c=d,External_Key__c='storage-history-'+String.valueOf(d),
            Scores_JSON__c=JSON.serialize(new M07V2Engine.Result()),Inputs_JSON__c='{"reflection":{"journal":"Original"}}',
            Revision__c=1,Daily_XP__c=0,Finalized__c=false,Work_Logged__c=false,Work_Excluded__c=false,
            Saved_Amount__c=100,Activity_JSON__c='{"actions":[]}',Achievements_JSON__c='[]',Tasks_JSON__c='[]');
    }
    @IsTest static void mergedRange(){
        M07Storage.allowForTest=true;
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
    @IsTest static void storageDashboardCounts(){
        M07Storage.allowForTest=true;
        Id pid=M07Api.profile(false).Id;
        Mark07_History__c oldDay=makeDay(pid,30);
        insert oldDay;
        System.assertEquals(0,M07Storage.archiveStatus().get('days'));
        Map<String,Object> before=M07Storage.status();
        System.assertEquals(1,before.get('eligible'));
        System.assertEquals(0,before.get('actions'));
        System.assertEquals(0,before.get('knowledge'));
        System.assertEquals(0,before.get('phases'));
        System.assertEquals(2,before.get('regularRecords'),'Profile plus one live History');
        System.assertEquals(4,before.get('estimatedRegularKB'));
        System.assertEquals(Date.today().addDays(-7),before.get('dailyCutoff'));
        System.assertEquals(Date.today().addDays(-30),before.get('historyCutoff'));
        System.assertEquals(1,M07Storage.archive());
        System.assertEquals(1,M07Storage.archiveStatus().get('days'));
        System.assertEquals(false,M07Storage.archiveStatus().get('atLeast'));
        // Re-archiving an indexed date is not a new archived day.
        System.assertEquals(1,M07Storage.archive());
        System.assertEquals(1,M07Storage.archiveStatus().get('days'));
        M07Archive.store(new List<Mark07_Archive__b>{new Mark07_Archive__b(Person__c=String.valueOf(UserInfo.getUserId()),Day_Key__c='2026-01-01')});
        System.assertEquals(1,M07Storage.archiveStatus().get('days'),'Other profiles must not be counted');
        System.assertEquals(1,M07Storage.verifyArchive());
        System.assertEquals(1,M07Storage.cleanHistory());
        System.assertEquals(0,M07Storage.status().get('history'));
        System.assertEquals(1,M07Storage.status().get('regularRecords'),'Archived copies do not count as regular records');
        System.assertEquals(1,M07Storage.archiveStatus().get('days'));
    }
    @IsTest static void guardedCleanup(){
        M07Storage.allowForTest=true;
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
        M07Storage.allowForTest=true;
        Mark07_Profile__c p=M07Api.profile(false);Date d=Date.today();
        Mark07_Daily__c dayRow=new Mark07_Daily__c(Profile__c=p.Id,Record_Date__c=d,External_Key__c=M07Api.key(p,'day-'+String.valueOf(d)),
            V2_Inputs_JSON__c='{"finance":{"saved":10,"impulse":1}}');
        Test.startTest();
        M07Archive.forbidRead=true;
        insert dayRow;
        dayRow.V2_Inputs_JSON__c='{"finance":{"saved":20,"impulse":1}}';
        update dayRow;
        M07Archive.forbidRead=false;
        Test.stopTest();
        System.assertEquals(20,[SELECT Cumulative_Savings__c FROM Mark07_Profile__c LIMIT 1].Cumulative_Savings__c);
        System.assertEquals(2,[SELECT Revision__c FROM Mark07_History__c LIMIT 1].Revision__c);
    }
    @IsTest static void independentChanges(){
        M07Storage.allowForTest=true;
        Id pid=M07Api.profile(false).Id;
        insert new Mark07_Action__c(Name='Study',Type__c='Goal',External_Key__c='goal',Profile__c=pid);
        insert new Mark07_Knowledge__c(Name='Idea',Type__c='Sticky Note',Content__c='Remember',External_Key__c='note',Profile__c=pid);
        Mark07_History__c h=[SELECT Activity_JSON__c,Daily_XP__c FROM Mark07_History__c LIMIT 1];
        System.assert(h.Activity_JSON__c.contains('Study')&&h.Activity_JSON__c.contains('Remember'));
        System.assertEquals(0,h.Daily_XP__c);
        insert new Mark07_Phase__c(Name='Phase test',External_Key__c='storage-phase',Profile__c=pid,
            Start_Date__c=Date.today().addDays(-2),Status__c='Active',Phase_Code__c='storage-phase');
        Map<String,Object> counts=M07Storage.status();
        System.assertEquals(1,counts.get('actions'));
        System.assertEquals(1,counts.get('knowledge'));
        System.assertEquals(1,counts.get('phases'));
    }
    @IsTest static void mixedProfileActivity(){
        M07Storage.allowForTest=true;
        Id currentId=M07Api.profile(false).Id;
        Mark07_Profile__c legacy=new Mark07_Profile__c(Name='Legacy',Display_Name__c='Legacy',Active__c=false,
            External_Key__c='legacy-activity',User_Key__c='legacy-activity',Journey_Start_Date__c=Date.today().addDays(-100),
            Total_XP__c=0,Level__c=1,Rank__c='Bronze I');
        insert legacy;
        Test.startTest();
        insert new List<Mark07_Action__c>{
            new Mark07_Action__c(Name='Current goal',Type__c='Goal',External_Key__c='mixed-current',Profile__c=currentId),
            new Mark07_Action__c(Name='Legacy goal',Type__c='Goal',External_Key__c='mixed-legacy',Profile__c=legacy.Id)
        };
        Test.stopTest();
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_History__c WHERE Profile__c=:currentId]);
        System.assertEquals(1,M07Storage.status().get('actions'),'Only active profile records count');
        Id legacyId=legacy.Id;
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_History__c WHERE Profile__c=:legacyId]);
        Mark07_History__c h=[SELECT Activity_JSON__c FROM Mark07_History__c WHERE Profile__c=:currentId LIMIT 1];
        System.assert(h.Activity_JSON__c.contains('Current goal'));
        System.assert(!h.Activity_JSON__c.contains('Legacy goal'));
    }
    @IsTest static void scheduledCopyLeavesHistory(){
        M07Storage.allowForTest=true;
        Id pid=M07Api.profile(false).Id;
        Mark07_History__c h=makeDay(pid,31);
        insert h;
        new M07ArchiveJob(null).execute(null);
        System.assertEquals(1,M07Storage.verifyArchive());
        System.assertEquals(1,[SELECT COUNT() FROM Mark07_History__c]);
    }
    @IsTest static void writeIndexPreservesArchiveTotals(){
        M07Storage.allowForTest=true;
        Mark07_Profile__c p=M07Api.profile(false);
        Mark07_History__c h=makeDay(p.Id,30);
        M07V2Engine.Result archivedScore=new M07V2Engine.Result();
        archivedScore.scores.put('discipline',80);archivedScore.xp=25;
        h.Scores_JSON__c=JSON.serialize(archivedScore);
        h.Daily_XP__c=25;h.Finalized__c=true;
        insert h;
        update new Mark07_Profile__c(Id=p.Id,Total_XP__c=25,Cumulative_Savings__c=100);
        System.assertEquals(1,M07Storage.archive());
        System.assertEquals(1,M07Storage.initializeWriteIndex());
        System.assertEquals(1,M07Storage.cleanHistory());
        System.assertEquals(0,[SELECT COUNT() FROM Mark07_History__c WHERE Record_Date__c=:h.Record_Date__c]);
        Date d=Date.today().addDays(-4);
        Test.startTest();
        M07Archive.forbidRead=true;
        try{
            p=M07Api.profile(true);
            Map<String,Object> first=new Map<String,Object>{
                'date'=>String.valueOf(d),'section'=>'finance','values'=>new Map<String,Object>{'saved'=>20,'impulse'=>1},
                'expectedRevision'=>0,'requestId'=>'archived-finance'};
            Map<String,Object> saved=(Map<String,Object>)M07V2Store.save(p,first);
            System.assertEquals(true,saved.get('exists'));
            Map<String,Object> retry=(Map<String,Object>)M07V2Store.save(M07Api.profile(true),first);
            System.assertEquals(saved.get('revision'),retry.get('revision'),'Retry is idempotent');
            Map<String,Object> rolling=(Map<String,Object>)saved.get('rollingBadges');
            System.assert(rolling.containsKey('discipline'),'Archived badge observation should be in range');
            M07V2Store.settings(M07Api.profile(true),new Map<String,Object>{'openingBalance'=>0,'savingsGoal'=>1000});
            Mark07_Profile__c stored=[SELECT Total_XP__c,Cumulative_Savings__c,Archive_Index_JSON__c FROM Mark07_Profile__c WHERE Id=:p.Id];
            System.assertEquals(25,stored.Total_XP__c);
            System.assertEquals(120,stored.Cumulative_Savings__c);
            System.assertNotEquals(null,stored.Archive_Index_JSON__c);
            M07V2Store.Timeline t=new M07V2Store.Timeline(M07Api.profile(false),false);
            System.assertEquals(120,t.totalSaved);
            System.assertEquals(25,t.totalXP);
            System.assert(t.checkins.contains(h.Record_Date__c));
        }finally{M07Archive.forbidRead=false;}
        Test.stopTest();
        // GET still retrieves the full archived snapshot, not the compact index.
        System.assert(JSON.serialize(M07V2Store.readDay(M07Api.profile(false),h.Record_Date__c)).contains('Original'));
        System.assertEquals(120,new M07V2Store.Timeline(M07Api.profile(false)).totalSaved);
    }

    @IsTest static void compressedIndexRead(){
        M07Storage.allowForTest=true;
        Mark07_Profile__c p=M07Api.profile(false);
        Date d=Date.today().addDays(-30);
        List<Object> entry=new List<Object>{String.valueOf(d),25,100,20,true,true,false,80,null,null,null,null,null};
        Compression.ZipWriter writer=new Compression.ZipWriter();
        writer.addEntry('index.json',Blob.valueOf(JSON.serialize(new List<Object>{entry})));
        update new Mark07_Profile__c(Id=p.Id,Archive_Index_JSON__c='zip:'+EncodingUtil.base64Encode(writer.getArchive()));
        M07ArchiveIndex indexData=M07ArchiveIndex.load(p);
        List<Mark07_History__c> merged=indexData.mergeLive(new List<Mark07_History__c>());
        System.assertEquals(1,merged.size());
        System.assertEquals(25,merged[0].Daily_XP__c);
        System.assertEquals(80,indexData.badgeDays(d).get(d).scores.get('discipline'));
    }

}