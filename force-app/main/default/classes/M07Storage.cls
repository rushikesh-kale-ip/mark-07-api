public with sharing class M07Storage implements Schedulable {
    private static final Integer BATCH_SIZE=5;
    private static List<Mark07_History__c> candidates(Id pid){
        Date cutoff=Date.today().addDays(-30);
        return Database.query('SELECT '+M07Archive.FIELDS+' FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c<=:cutoff ORDER BY Record_Date__c LIMIT :BATCH_SIZE');
    }
    @AuraEnabled public static Map<String,Object> status(){
        Id pid=M07Api.profile(false).Id;
        Date cutoff=Date.today().addDays(-30),dailyCutoff=Date.today().addDays(-7);
        Map<String,Object> info=new Map<String,Object>{
            'dailyCutoff'=>dailyCutoff,'historyCutoff'=>cutoff,'archiveBatch'=>BATCH_SIZE,'dailyBatch'=>25,
            'daily'=>[SELECT COUNT() FROM Mark07_Daily__c WHERE Profile__c=:pid],
            'history'=>[SELECT COUNT() FROM Mark07_History__c WHERE Profile__c=:pid],
            'eligible'=>[SELECT COUNT() FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c<=:cutoff],
            'dailyEligible'=>[SELECT COUNT() FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c<=:dailyCutoff AND V2_Revision__c!=null]};
        // Fine-grained estimate for this profile only; OrgLimits reports whole MB.
        Integer actionCount=[SELECT COUNT() FROM Mark07_Action__c WHERE Profile__c=:pid];
        Integer knowledgeCount=[SELECT COUNT() FROM Mark07_Knowledge__c WHERE Profile__c=:pid];
        Integer phaseCount=[SELECT COUNT() FROM Mark07_Phase__c WHERE Profile__c=:pid];
        info.put('actions',actionCount);
        info.put('knowledge',knowledgeCount);
        info.put('phases',phaseCount);
        Integer notes=[SELECT COUNT() FROM Mark07_Note__c WHERE Profile__c=:pid];
        info.put('notes',notes);
        info.put('pendingNotes',[SELECT COUNT() FROM Mark07_Note__c WHERE Profile__c=:pid AND Pending__c=true]);
        Integer regularRecords=1+notes+(Integer)info.get('daily')+(Integer)info.get('history')+actionCount+knowledgeCount+phaseCount;
        info.put('regularRecords',regularRecords);
        info.put('estimatedRegularKB',regularRecords*2);
        for(System.OrgLimit lim:System.OrgLimits.getAll()){
            if(lim.getName()=='DataStorageMB'){info.put('used',lim.getValue());info.put('capacity',lim.getLimit());}
        }
        return info;
    }
    // Dashboard-only request. Keep Big Object reads outside normal DML and
    // report schedule information separately from archive verification.
    @AuraEnabled public static Map<String,Object> archiveStatus(){
        Id pid=M07Api.profile(false).Id;
        Map<String,Object> info=M07Archive.countDays(pid);
        try{
            Integer copies=M07NoteSync.countCopies(pid);
            info.put('noteCopies',Math.min(copies,10000));
            info.put('noteLowerBound',copies>10000);
        }catch(Exception e){info.put('noteCopies',null);}
        String jobName='MARK07 archive '+UserInfo.getUserId();
        try{
            List<CronTrigger> jobs=[SELECT State,NextFireTime,PreviousFireTime FROM CronTrigger WHERE CronJobDetail.Name=:jobName AND State!='DELETED' LIMIT 1];
            info.put('scheduleState',jobs.isEmpty()?'Not found':jobs[0].State);
            if(!jobs.isEmpty()){
                info.put('nextRun',jobs[0].NextFireTime);
                info.put('previousRun',jobs[0].PreviousFireTime);
            }
        }catch(Exception e){info.put('scheduleState','Unavailable');}
        return info;
    }
    @AuraEnabled public static Integer archive(){
        Id pid=M07Api.profile(false).Id;
        List<Mark07_Archive__b> rows=new List<Mark07_Archive__b>();
        for(Mark07_History__c h:candidates(pid))rows.add(M07Archive.encode(h));
        M07Archive.store(rows);
        return rows.size();
    }
    public void execute(SchedulableContext ctx){
        System.enqueueJob(new M07ArchiveJob(null));
        syncNotes();
    }
    @AuraEnabled public static Integer syncNotes(){
        Id pid=M07Api.profile(false).Id;
        Integer pending=[SELECT COUNT() FROM Mark07_Note__c WHERE Profile__c=:pid AND Pending__c=true];
        if(pending>0)System.enqueueJob(new M07NoteSync(pid,null));
        return pending;
    }
    private static List<Mark07_History__c> verified(Id pid){
        List<Mark07_History__c> live=candidates(pid);
        if(live.isEmpty())return live;
        Set<Id> ids=new Map<Id,Mark07_History__c>(live).keySet();
        live=Database.query('SELECT '+M07Archive.FIELDS+' FROM Mark07_History__c WHERE Id IN :ids AND Profile__c=:pid FOR UPDATE');
        Set<Date> dates=new Set<Date>();
        for(Mark07_History__c h:live){
            dates.add(h.Record_Date__c);
            List<Mark07_History__c> copies=M07Archive.read(pid,h.Record_Date__c,h.Record_Date__c,1,'full');
            if(copies.size()!=1||!M07Archive.matches(h,copies[0]))throw new AuraHandledException('Archive and verify this batch first.');
        }
        if([SELECT COUNT() FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c IN :dates]>0)
            throw new AuraHandledException('Clean up matching Daily rows before deleting History.');
        return live;
    }
    public static Integer initializeWriteIndex(){return M07ArchiveIndex.rebuild(M07Api.profile(true));}
    @AuraEnabled public static Integer verifyArchive(){return verified(M07Api.profile(false).Id).size();}
    @AuraEnabled public static Integer cleanHistory(){
        Mark07_Profile__c p=M07Api.profile(true);
        List<Mark07_History__c> live=verified(p.Id);
        M07ArchiveIndex.rememberVerified(p,live);
        delete live;
        return live.size();
    }
    @AuraEnabled public static Integer cleanDaily(){
        Id pid=M07Api.profile(true).Id;Date cutoff=Date.today().addDays(-7);
        List<Mark07_Daily__c> rows=[SELECT Id FROM Mark07_Daily__c WHERE Profile__c=:pid AND V2_Revision__c!=null AND Record_Date__c<=:cutoff ORDER BY Record_Date__c LIMIT 25];
        delete rows;
        return rows.size();
    }
    @AuraEnabled public static Integer restoreDay(Date day){
        Id pid=M07Api.profile(true).Id;
        if(day==null||day>Date.today().addDays(-30))throw new AuraHandledException('Choose an archived date.');
        if([SELECT COUNT() FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c=:day]>0)
            throw new AuraHandledException('Live history already exists for this date.');
        List<Mark07_History__c> rows=M07Archive.read(pid,day,day,1,'full');
        if(rows.isEmpty())throw new AuraHandledException('No archive for this date.');
        insert rows;
        return 1;
    }
}
