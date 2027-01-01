public with sharing class M07Storage implements Schedulable {
    private static final Integer BATCH_SIZE=5;
    @TestVisible private static Boolean allowForTest=false;
    @TestVisible private static Boolean ownerAllowed(String actor,String owner,Boolean granted,Boolean guest){
        return !guest && granted && String.isNotBlank(owner) && String.isNotBlank(actor) && actor.equals(owner);
    }
    private static void requireOwner(){
        if(Test.isRunningTest() && allowForTest)return;
        if(!ownerAllowed(String.valueOf(UserInfo.getUserId()),Label.M07_Notification_Owner,
            !Test.isRunningTest() && FeatureManagement.checkPermission('M07_Manage_Storage'),UserInfo.getUserType()=='Guest'))
            throw new AuraHandledException('MARK 07 owner access required.');
    }
    private static List<Mark07_History__c> candidates(Id pid){
        Date cutoff=Date.today().addDays(-30);
        return Database.query('SELECT '+M07Archive.FIELDS+' FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c<=:cutoff ORDER BY Record_Date__c LIMIT :BATCH_SIZE');
    }
    @AuraEnabled public static Map<String,Object> status(){
        requireOwner();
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
        requireOwner();
        Id pid=M07Api.profile(false).Id;
        Map<String,Object> info=new Map<String,Object>();
        try{info.putAll(M07Archive.countDays(pid));}catch(Exception e){info.put('historyCountUnavailable',true);}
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
    // Monitoring does not send messages, invoke AI or write records.
    // All profile-specific information is scoped to the authenticated owner.
    @AuraEnabled public static Map<String,Object> monitor(){
        requireOwner();
        Id pid=M07Api.profile(false).Id;
        Id actor=UserInfo.getUserId();
        Map<String,Object> info=new Map<String,Object>{'checkedAt'=>System.now()};
        List<Map<String,Object>> limitsData=new List<Map<String,Object>>();
        try{
            for(System.OrgLimit resource:System.OrgLimits.getAll()){
                limitsData.add(new Map<String,Object>{'name'=>resource.getName(),
                    'used'=>resource.getValue(),'maximum'=>resource.getLimit()});
            }
            info.put('limits',limitsData);
        }catch(Exception e){info.put('limitsError',true);}
        try{
            List<Map<String,Object>> schedules=new List<Map<String,Object>>();
            for(CronTrigger job:[SELECT Id,CronJobDetail.Name,State,PreviousFireTime,NextFireTime,
                    TimesTriggered,TimeZoneSidKey FROM CronTrigger
                    WHERE OwnerId=:actor AND CronJobDetail.Name LIKE 'MARK07%' AND State!='DELETED'
                    ORDER BY NextFireTime ASC NULLS LAST LIMIT 50]){
                String jobName=job.CronJobDetail.Name.replace(' '+String.valueOf(actor),'');
                schedules.add(new Map<String,Object>{'key'=>job.Id,'name'=>jobName,
                    'state'=>job.State,'lastRun'=>job.PreviousFireTime,'nextRun'=>job.NextFireTime,
                    'runs'=>job.TimesTriggered,'timezone'=>job.TimeZoneSidKey});
            }
            info.put('schedules',schedules);
        }catch(Exception e){info.put('schedulesError',true);}
        try{
            List<Map<String,Object>> jobs=new List<Map<String,Object>>();
            for(AsyncApexJob job:[SELECT Id,ApexClass.Name,JobType,Status,CreatedDate,CompletedDate,
                    NumberOfErrors,JobItemsProcessed,TotalJobItems FROM AsyncApexJob
                    WHERE CreatedById=:actor AND ApexClass.Name LIKE 'M07%' AND JobType!='BatchApexWorker'
                    ORDER BY CreatedDate DESC LIMIT 40]){
                jobs.add(new Map<String,Object>{'key'=>job.Id,'name'=>job.ApexClass.Name,
                    'type'=>job.JobType,'state'=>job.Status,'created'=>job.CreatedDate,
                    'completed'=>job.CompletedDate,'errors'=>job.NumberOfErrors,
                    'processed'=>job.JobItemsProcessed,'total'=>job.TotalJobItems});
            }
            info.put('jobs',jobs);
        }catch(Exception e){info.put('jobsError',true);}
        try{
            Mark07_Profile__c row=[SELECT Push_Token__c,Delivery_Log__c FROM Mark07_Profile__c WHERE Id=:pid];
            info.put('deviceRegistered',String.isNotBlank(row.Push_Token__c));
            info.put('firebaseConfigured',Pattern.matches('[a-z][a-z0-9-]{4,29}',Label.M07_Firebase_Project));
            info.put('telegramConfigured',Label.M07_Notification_Owner==String.valueOf(actor)
                && Pattern.matches('-?[0-9]+',Label.M07_Telegram_Chat));
            info.put('coachPermission',FeatureManagement.checkPermission('M07_Use_Coach'));
            info.put('inboxCount',[SELECT COUNT() FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c='Notification']);
            try{
                M07Studio.Settings prefs=M07Studio.getSettings(pid);
                info.put('remindersEnabled',prefs.enabled);
                info.put('reminderCap',prefs.dailyCap);
            }catch(Exception e){info.put('settingsError',true);}
            // Only expose receipt dates and provider outcomes, not private message content.
            if(String.isNotBlank(row.Delivery_Log__c)){
                try{
                    List<M07Delivery.Receipt> receipts=(List<M07Delivery.Receipt>)JSON.deserialize(row.Delivery_Log__c,List<M07Delivery.Receipt>.class);
                    for(M07Delivery.Receipt receipt:receipts){
                        if(receipt==null||String.isBlank(receipt.day))continue;
                        Date observed=Date.valueOf(receipt.day);
                        if(receipt.push=='ACCEPTED' && (info.get('lastPushAccepted')==null||observed>(Date)info.get('lastPushAccepted')))
                            info.put('lastPushAccepted',observed);
                        if(receipt.telegram=='ACCEPTED' && (info.get('lastTelegramAccepted')==null||observed>(Date)info.get('lastTelegramAccepted')))
                            info.put('lastTelegramAccepted',observed);
                    }
                }catch(Exception e){info.put('receiptsError',true);}
            }
            // AI summaries are long text fields, not SOQL filterable. A bounded
            // live-history scan reports the most recent *recorded day* with a review.
            for(Mark07_History__c day:[SELECT Record_Date__c,AI_Summary__c FROM Mark07_History__c
                    WHERE Profile__c=:pid ORDER BY Record_Date__c DESC LIMIT 30]){
                if(String.isNotBlank(day.AI_Summary__c)){
                    info.put('lastReviewDay',day.Record_Date__c);
                    break;
                }
            }
        }catch(Exception e){info.put('servicesError',true);}
        return info;
    }

    // Explicit operator action only; return a provider result, never a token,
    // response body, prompt, credential value or private coaching message.
    @AuraEnabled public static Map<String,Object> probe(String service){
        requireOwner();
        Id pid=M07Api.profile(false).Id;
        String outcome;
        Boolean accepted=false;
        try{
            if(service=='telegram'){
                accepted=M07Notify.telegram('MARK 07 · Control panel connection test');
                outcome=accepted?'ACCEPTED':'TELEGRAM_NOT_CONFIRMED';
            }else if(service=='push'){
                Mark07_Profile__c device=[SELECT Push_Token__c FROM Mark07_Profile__c WHERE Id=:pid];
                outcome=M07Notify.pushStatus(device.Push_Token__c,'MARK 07','Control panel connection test.',
                    '/notification-settings','m07-control-'+System.now().getTime());
                accepted=outcome=='ACCEPTED';
            }else if(service=='coach'){
                if(!FeatureManagement.checkPermission('M07_Use_Coach') && !Test.isRunningTest()){
                    outcome='COACH_PERMISSION_REQUIRED';
                }else{
                    String sample=M07Coach.previewSample();
                    accepted=String.isNotBlank(sample);
                    outcome=accepted?'RESPONSE_VALIDATED':'COACH_NO_RESPONSE';
                }
            }else{
                outcome='UNKNOWN_SERVICE';
            }
        }catch(Exception e){
            outcome=service=='coach'?'COACH_TEST_FAILED':'CONNECTION_TEST_FAILED';
        }
        return new Map<String,Object>{'accepted'=>accepted,'outcome'=>outcome,'checkedAt'=>System.now()};
    }
    @AuraEnabled public static Integer archive(){
        requireOwner();
        Id pid=M07Api.profile(false).Id;
        List<Mark07_Archive__b> rows=new List<Mark07_Archive__b>();
        for(Mark07_History__c h:candidates(pid))rows.add(M07Archive.encode(h));
        M07Archive.store(rows);
        return rows.size();
    }
    public void execute(SchedulableContext ctx){
        System.enqueueJob(new M07ArchiveJob(null));
        syncNotesInternal();
    }
    @AuraEnabled public static Integer syncNotes(){
        requireOwner();
        return syncNotesInternal();
    }
    private static Integer syncNotesInternal(){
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
    @AuraEnabled public static Integer verifyArchive(){
        requireOwner();return verified(M07Api.profile(false).Id).size();}
    @AuraEnabled public static Integer cleanHistory(){
        requireOwner();
        Mark07_Profile__c p=M07Api.profile(true);
        List<Mark07_History__c> live=verified(p.Id);
        M07ArchiveIndex.rememberVerified(p,live);
        delete live;
        return live.size();
    }
    @AuraEnabled public static Integer cleanDaily(){
        requireOwner();
        Id pid=M07Api.profile(true).Id;Date cutoff=Date.today().addDays(-7);
        List<Mark07_Daily__c> rows=[SELECT Id FROM Mark07_Daily__c WHERE Profile__c=:pid AND V2_Revision__c!=null AND Record_Date__c<=:cutoff ORDER BY Record_Date__c LIMIT 25];
        delete rows;
        return rows.size();
    }
    @AuraEnabled public static Integer restoreDay(Date day){
        requireOwner();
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