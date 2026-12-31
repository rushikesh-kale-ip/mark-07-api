public with sharing class M07V2Store {
    public class ConflictException  extends Exception {}
    private static final String COLUMNS=M07Archive.FIELDS;
    private static Map<String,Object> mapJson(String valueText){return String.isBlank(valueText)?new Map<String,Object>():M07V2Inputs.objectMap(JSON.deserializeUntyped(valueText));}
    private static List<Object> listJson(String valueText){return String.isBlank(valueText)?new List<Object>():(List<Object>)JSON.deserializeUntyped(valueText);}
    private static String pack(Object value,Integer limitValue){
        String jsonValue=JSON.serialize(value,false);
        M07Api.require(jsonValue.length()<=limitValue,'Snapshot field capacity exceeded; original data retained');
        return jsonValue;
    }
    public static M07V2Engine.Result resultOf(Mark07_History__c row){
        // Deserialize dynamic nested graph/explanation data untyped, then restore typed scalars explicitly.
        Map<String,Object> raw=mapJson(row.Scores_JSON__c);
        M07V2Engine.Result result=new M07V2Engine.Result();
        Map<String,Object> sc=M07V2Inputs.objectMap(raw.get('scores'));
        for(String k:sc.keySet())result.scores.put(k,sc.get(k)==null?null:M07V2Inputs.numberValue(sc.get(k)));
        result.series=M07V2Inputs.objectMap(raw.get('series'));
        result.explanation=M07V2Inputs.objectMap(raw.get('explanation'));
        Map<String,Object> units=M07V2Inputs.objectMap(raw.get('scoreUnits'));
        for(String k:units.keySet())result.scoreUnits.put(k,(String)units.get(k));
        Map<String,Object> done=M07V2Inputs.objectMap(raw.get('finalized'));
        for(String k:done.keySet())result.finalized.put(k,(Boolean)done.get(k));
        Map<String,Object> categories=M07V2Inputs.objectMap(raw.get('categoryXP')),skills=M07V2Inputs.objectMap(raw.get('skillXP'));
        for(String k:categories.keySet())result.categoryXP.put(k,M07V2Inputs.numberValue(categories.get(k)).intValue());
        for(String k:skills.keySet())result.skillXP.put(k,M07V2Inputs.numberValue(skills.get(k)).intValue());
        result.xp=M07V2Inputs.numberValue(raw.get('xp')).intValue();
        result.logged=(Boolean)raw.get('logged');result.worked=(Boolean)raw.get('worked');result.workExcluded=(Boolean)raw.get('workExcluded');
        result.dailyStrain=M07V2Inputs.readNumber(raw.get('dailyStrain'));result.saved=M07V2Inputs.readNumber(raw.get('saved'));
        return result;
    }
    private static Integer revision(Mark07_History__c row){return row==null?0:M07Api.num(row.Revision__c);}
    private static Mark07_History__c findDay(Mark07_Profile__c profileRow,Date dt,Boolean includeArchive){
        List<Mark07_History__c> rows=Database.queryWithBinds('SELECT '+COLUMNS+' FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c=:dt LIMIT 2',
            new Map<String,Object>{'pid'=>profileRow.Id,'dt'=>dt},AccessLevel.USER_MODE);
        M07Api.require(rows.size()<2,'Duplicate history date');
        if(includeArchive && rows.isEmpty() && dt<=Date.today().addDays(-30))rows=M07Archive.read(profileRow.Id,dt,dt,1,'full');
        return rows.isEmpty()?null:rows[0];
    }
    // Rebuild from source inputs, never accept exported totals or direct record IDs.
    public static String restoreDay(Mark07_Profile__c p,Map<String,Object> data){
        M07Api.require((String)data.get('profileKey')==p.External_Key__c && M07Api.str(data.get('version'))=='2','Backup owner or version mismatch');
        Map<String,Object> item=M07V2Inputs.objectMap(data.get('item'));
        Date dt=M07Api.day((String)item.get('date'));
        M07Api.require(dt<=Date.today() && dt>=p.Journey_Start_Date__c && item.get('externalKey')==M07Api.key(p,'history-'+String.valueOf(dt)),'Invalid history key or date');
        Id pid=p.Id;
        Mark07_History__c old=findDay(p,dt,false);
        // Source records can create an empty, revision-zero activity shell for today.
        Boolean shell=old!=null && revision(old)==0 && String.isBlank(old.Tasks_JSON__c) &&
            mapJson(old.Inputs_JSON__c).isEmpty() && M07Api.num(old.Daily_XP__c)==0;
        if(old!=null && !shell && data.get('replace')!=true)return 'skipped';
        if(old!=null && !shell)M07Api.require(dt>=Date.today().addDays(-4) && revision(old)==M07Api.num(M07V2Inputs.numberValue(item.get('revision'))),'Only unchanged recent days can be replaced');
        if(old==null||shell){
            for(Mark07_History__c archived:M07ArchiveIndex.load(p).mergeLive(new List<Mark07_History__c>()))
                if(archived.Record_Date__c==dt)return 'archived';
            M07Api.require([SELECT COUNT() FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c=:dt]==0,'Unpaired Daily record. Reconcile first.');
            Timeline ledger=new Timeline(p,false);
            if(M07Api.num(p.Total_XP__c)>ledger.totalXP){
                AggregateResult legacy=[SELECT SUM(Daily_XP__c) points FROM Mark07_Daily__c WHERE Profile__c=:pid AND V2_Revision__c=null];
                M07Api.require(M07Api.num(p.Total_XP__c)==ledger.totalXP+M07Api.num((Decimal)legacy.get('points')),'Retained XP detected. Reconcile before restore.');
            }
        }
        Map<String,Object> inputs=M07V2Inputs.objectMap(item.get('inputs'));
        for(String sectionKey:new List<String>(inputs.keySet()))
            inputs.put(sectionKey,M07V2Inputs.clean(sectionKey,M07V2Inputs.objectMap(inputs.get(sectionKey))));
        List<Object> done=(old==null||shell)?(List<Object>)item.get('completedTasks'):listJson(old.Tasks_JSON__c);
        if(done==null)done=new List<Object>();
        Set<String> keys=new Set<String>();
        for(Object raw:done){
            Map<String,Object> t=M07V2Inputs.objectMap(raw);
            String key=(String)t.get('key');
            M07Api.require(String.isNotBlank(key) && keys.add(key) && t.get('completed') instanceof Boolean,'Invalid task history');
        }
        if(!keys.isEmpty())M07Api.require([SELECT COUNT() FROM Mark07_Action__c WHERE Profile__c=:pid AND External_Key__c IN :keys]==0,'Task is still active');
        String summary=(String)item.get('aiSummary');
        M07Api.require(summary==null || summary.length()<=4096,'Review too long');
        if(data.get('preview')==true)return old==null?'new':'replace';
        start(p,dt);
        restoring=true;
        try{
        if(dt>=Date.today().addDays(-4))persist(p,dt,old,inputs,done,null,null);
        else snapshot(p,dt,old,new Map<String,Object>(),inputs,done,null,null,pack(inputs,32768));
        }finally{restoring=false;}
        Mark07_History__c saved=findDay(p,dt,false);
        M07Api.require(saved!=null,'History not created. Check trigger.');
        if(old==null||shell){
            saved.AI_Summary__c=summary;
            if(item.get('activity')!=null)saved.Activity_JSON__c=pack(item.get('activity'),131072);
            update saved;
        }
        return old==null?'created':'replaced';
    }
    private static void start(Mark07_Profile__c p,Date dt){
        M07Api.require(p.Journey_Start_Date__c!=null&&dt>=p.Journey_Start_Date__c&&dt<=Date.today(),'Day outside tracking period');
        if(p.V2_Start_Date__c!=null){M07Api.require(dt>=p.V2_Start_Date__c,'Date belongs to legacy tracking');return;}
        Id pid=p.Id;
        // A legacy date must not be reinterpreted using a different set of input codes.
        M07Api.require([SELECT COUNT() FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c>=:dt WITH USER_MODE]==0,
            'Choose a date after the last legacy Daily record. Legacy migration is separate.');
        p.V2_Start_Date__c=dt;
        update new Mark07_Profile__c(Id=pid,V2_Start_Date__c=dt);
    }
    private static Boolean restoring=false;
    private static String skillLabel(Mark07_Profile__c p,Map<String,Object> inputs,Map<String,Object> priorInputs,M07V2Engine.Result prior){
        String k=M07Api.str(M07V2Inputs.section(inputs,'wellness').get('skill'));
        if(k==null)return null;
        String oldKey=M07Api.str(M07V2Inputs.section(priorInputs,'wellness').get('skill'));
        if(k==oldKey&&prior!=null&&prior.series.get('skillLabel')!=null)return (String)prior.series.get('skillLabel');
        Id pid=p.Id;
        if(restoring){
            List<Mark07_Action__c> historical=[SELECT Name FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c='Skill' AND External_Key__c=:k WITH USER_MODE LIMIT 2];
            M07Api.require(historical.size()==1,'Restore the referenced skill first');
            return historical[0].Name;
        }
        List<Mark07_Action__c> skills=[SELECT Name FROM Mark07_Action__c WHERE Profile__c=:pid AND Type__c='Skill' AND External_Key__c=:k AND Skill_Status__c='Active' AND Active__c=true WITH USER_MODE LIMIT 2];
        M07Api.require(skills.size()==1,'Choose an active skill by its external key');
        return skills[0].Name;
    }
    public static Object save(Mark07_Profile__c p,Map<String,Object> request){
        M07Api.require(request.keySet()==new Set<String>{'date','section','values','expectedRevision','requestId'},'Expected date, section, values, expectedRevision and requestId');
        Date dt=M07Api.day(M07Api.str(request.get('date')));
        M07Api.require(dt>=Date.today().addDays(-4) && dt<=Date.today(),'Only today and the previous four days can be edited.');
        String sec=M07Api.str(request.get('section')),req=M07Api.str(request.get('requestId'));
        M07Api.require(request.get('requestId') instanceof String && !String.isBlank(req)&&req.length()<=100,'Invalid requestId');
        Decimal rev=M07V2Inputs.numberValue(request.get('expectedRevision'));
        M07Api.require(rev>=0&&rev<=2147483646&&rev.setScale(0)==rev,'Invalid expectedRevision');
        Map<String,Object> values=M07V2Inputs.clean(sec,M07V2Inputs.objectMap(request.get('values')));
        if(sec=='timeLog')M07Api.require(Mark07_Daily__c.Time_Log__c.getDescribe().isAccessible() && Mark07_Daily__c.Time_Log__c.getDescribe().isUpdateable(),'Time log field permission required');
        Mark07_History__c old=findDay(p,dt,false);
        String hashValue=EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',Blob.valueOf(JSON.serialize(request))));
        if(old!=null&&old.Last_Request_Id__c==req){
            if(old.Last_Request_Hash__c!=hashValue)throw new ConflictException('requestId already used with different values');
            return readDay(p,dt,false);
        }
        if(rev!=revision(old))throw new ConflictException('Stale revision; reload this date');
        start(p,dt);
        Map<String,Object> inputs=old==null?new Map<String,Object>():mapJson(old.Inputs_JSON__c);
        inputs.put(sec,values);
        return persist(p,dt,old,inputs,old==null?new List<Object>():listJson(old.Tasks_JSON__c),req,hashValue);
    }
    public static Object completeTask(Mark07_Profile__c p,String k){return finishTask(p,k,true);}
    public static Object deleteTask(Mark07_Profile__c p,String k){return finishTask(p,k,false);}
    private static Object finishTask(Mark07_Profile__c p,String k,Boolean completed){
        Date dt=Date.today();
        Mark07_History__c old=findDay(p,dt,false);
        List<Object> done=old==null?new List<Object>():listJson(old.Tasks_JSON__c);
        for(Object item:done)if(M07V2Inputs.objectMap(item).get('key')==k){
            M07Api.require(M07V2Inputs.objectMap(item).get('completed')==completed,'Task already removed');
            return readDay(p,dt,false);
        }
        start(p,dt);
        SObject taskRow=M07Catalog.find(p,'tasks',k);
        done.add(new Map<String,Object>{'key'=>k,'name'=>taskRow.get('Name'),'priority'=>taskRow.get('Priority__c'),
            'obstacle'=>taskRow.get('Obstacle__c'),'task'=>M07Catalog.view(taskRow,'tasks'),'completed'=>completed,'deleted'=>!completed,'completedAt'=>completed?System.now():null,'deletedAt'=>completed?null:System.now()});
        Map<String,Object> inputs=old==null?new Map<String,Object>():mapJson(old.Inputs_JSON__c);
        Object response=persist(p,dt,old,inputs,done,null,null);
        Database.delete(taskRow,AccessLevel.USER_MODE);
        return response;
    }
    private static Object persist(Mark07_Profile__c p,Date dt,Mark07_History__c old,Map<String,Object> inputs,List<Object> tasks,String req,String hashValue){
        M07Api.require(Schema.SObjectType.Mark07_History__c.isAccessible()&&Schema.SObjectType.Mark07_Daily__c.isAccessible(),'Daily history access required');
        Id pid=p.Id;
        List<Mark07_Daily__c> workRows=[SELECT Id,V2_Revision__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c=:dt WITH USER_MODE LIMIT 2];
        M07Api.require(workRows.size()<2,'Duplicate working date');
        M07Api.require(workRows.isEmpty()||workRows[0].V2_Revision__c!=null,'Legacy Daily record is protected');
        Mark07_Daily__c working=workRows.isEmpty()?new Mark07_Daily__c(Profile__c=pid,Record_Date__c=dt,External_Key__c=M07Api.key(p,'day-'+String.valueOf(dt))):new Mark07_Daily__c(Id=workRows[0].Id);
        working.V2_Inputs_JSON__c=pack(inputs,32768);
        if(old!=null && !inputs.containsKey('timeLog') && mapJson(old.Inputs_JSON__c).containsKey('timeLog'))working.Time_Log__c=null;
        if(inputs.containsKey('timeLog'))working.Time_Log__c=(String)M07V2Inputs.section(inputs,'timeLog').get('text');
        working.V2_Revision__c=revision(old)+1;
        pendingProfile=p;pendingOld=old;pendingTasks=tasks;pendingRequest=req;pendingHash=hashValue;
        try{upsert working;}finally{
            pendingProfile=null;pendingOld=null;pendingTasks=null;pendingRequest=null;pendingHash=null;
        }
        return readDay(p,dt,false);
    }
    private static Mark07_Profile__c pendingProfile;
    private static Mark07_History__c pendingOld;
    private static List<Object> pendingTasks;
    private static String pendingRequest,pendingHash;
    public static void dailyChange(List<Mark07_Daily__c> rows,Map<Id,Mark07_Daily__c> previous,Boolean beforeSave){
        for(Mark07_Daily__c working:rows){
            Mark07_Daily__c priorDay=previous==null?null:previous.get(working.Id);
            if(priorDay!=null && priorDay.V2_Revision__c!=null)
                M07Api.require(working.Profile__c==priorDay.Profile__c && working.Record_Date__c==priorDay.Record_Date__c && working.V2_Revision__c!=null,'Daily identity is immutable');
            if(working.V2_Revision__c==null && working.V2_Inputs_JSON__c==null)continue;
            M07Api.require(rows.size()==1,'Submit one V2 day per transaction');
            Mark07_Profile__c p=pendingProfile==null?M07Api.profile(true):pendingProfile;
            Date dt=working.Record_Date__c;
            M07Api.require(p.Id==working.Profile__c && dt!=null && dt>=Date.today().addDays(-4) && dt<=Date.today(),'Invalid profile or edit window');
            Mark07_History__c old=pendingProfile==null?findDay(p,dt,false):pendingOld;
            Map<String,Object> inputs=mapJson(working.V2_Inputs_JSON__c);
            if(beforeSave){
                M07Api.require(priorDay==null||priorDay.V2_Revision__c!=null,'Legacy Daily is protected');
                M07Api.require(working.External_Key__c==M07Api.key(p,'day-'+String.valueOf(dt)),'Invalid day key');
                if(pendingProfile==null){
                    start(p,dt);
                    M07Api.require(priorDay==null||priorDay.V2_Revision__c==revision(old),'Reload this day');
                    for(String sectionKey:new List<String>(inputs.keySet()))inputs.put(sectionKey,M07V2Inputs.clean(sectionKey,M07V2Inputs.objectMap(inputs.get(sectionKey))));
                    // Direct updates to the textarea or the JSON converge on the same snapshot.
                    if((priorDay==null && working.Time_Log__c!=null) || (priorDay!=null && !sameValue(working.Time_Log__c,priorDay.Time_Log__c))){
                        String logText=working.Time_Log__c==null?'':working.Time_Log__c;
                        inputs.put('timeLog',M07V2Inputs.clean('timeLog',new Map<String,Object>{'text'=>logText}));
                    }else if(inputs.containsKey('timeLog')){
                        working.Time_Log__c=(String)M07V2Inputs.section(inputs,'timeLog').get('text');
                    }else if(working.Time_Log__c!=null){
                        inputs.put('timeLog',M07V2Inputs.clean('timeLog',new Map<String,Object>{'text'=>working.Time_Log__c}));
                    }
                    working.V2_Inputs_JSON__c=pack(inputs,32768);
                }
                working.V2_Revision__c=revision(old)+1;
            }else{
                List<Object> done=pendingTasks!=null?pendingTasks:old==null?new List<Object>():listJson(old.Tasks_JSON__c);
                snapshot(p,dt,old,old==null?new Map<String,Object>():mapJson(old.Inputs_JSON__c),inputs,done,pendingRequest,pendingHash,working.V2_Inputs_JSON__c);
            }
        }
    }
    public static void protectDaily(List<Mark07_Daily__c> rows){
        Set<Id> ids=new Set<Id>();Set<Date> dates=new Set<Date>();
        for(Mark07_Daily__c d:rows){ids.add(d.Profile__c);dates.add(d.Record_Date__c);}
        Map<String,Mark07_History__c> snapshots=new Map<String,Mark07_History__c>();
        for(Mark07_History__c h:[SELECT Profile__c,Record_Date__c,Revision__c,Inputs_JSON__c FROM Mark07_History__c WHERE Profile__c IN :ids AND Record_Date__c IN :dates])
            snapshots.put(String.valueOf(h.Profile__c)+String.valueOf(h.Record_Date__c),h);
        for(Mark07_Daily__c d:rows){
            Mark07_History__c h=snapshots.get(String.valueOf(d.Profile__c)+String.valueOf(d.Record_Date__c));
            if(d.V2_Revision__c==null || h==null || d.V2_Revision__c!=h.Revision__c || d.V2_Inputs_JSON__c==null || !matchingInputs(d.V2_Inputs_JSON__c,h.Inputs_JSON__c))
                d.addError('A matching history snapshot is required before cleanup.');
        }
    }
    private static Boolean matchingInputs(String leftJson,String rightJson){
        if(String.isBlank(leftJson)||String.isBlank(rightJson))return false;
        try{return sameValue(JSON.deserializeUntyped(leftJson),JSON.deserializeUntyped(rightJson));}
        catch(Exception ex){return false;}
    }
    private static Boolean sameValue(Object a,Object b){
        if(a==null||b==null)return a==null&&b==null;
        if(a instanceof Map<String,Object> && b instanceof Map<String,Object>){
            Map<String,Object> x=(Map<String,Object>)a,y=(Map<String,Object>)b;
            if(x.size()!=y.size())return false;
            for(String k:x.keySet())if(!y.containsKey(k)||!sameValue(x.get(k),y.get(k)))return false;
            return true;
        }
        if(a instanceof List<Object> && b instanceof List<Object>){
            List<Object> x=(List<Object>)a,y=(List<Object>)b;
            if(x.size()!=y.size())return false;
            for(Integer i=0;i<x.size();i++)if(!sameValue(x[i],y[i]))return false;
            return true;
        }
        if(a instanceof String && b instanceof String)return ((String)a).equals((String)b);
        if((a instanceof Decimal||a instanceof Integer||a instanceof Long||a instanceof Double) && (b instanceof Decimal||b instanceof Integer||b instanceof Long||b instanceof Double))
            return Decimal.valueOf(String.valueOf(a))==Decimal.valueOf(String.valueOf(b));
        return JSON.serialize(a).equals(JSON.serialize(b));
    }
    private static void snapshot(Mark07_Profile__c p,Date dt,Mark07_History__c old,Map<String,Object> priorInputs,Map<String,Object> inputs,List<Object> tasks,String req,String hashValue,String storedInputs){
        M07V2Engine.Result prior=old==null?null:resultOf(old);
        Integer completedCount=0;
        for(Object task:tasks)if(M07V2Inputs.objectMap(task).get('completed')==true)completedCount++;
        M07V2Engine.Result current=M07V2Engine.calculate(inputs,completedCount);
        String label=skillLabel(p,inputs,priorInputs,prior);
        current.series.put('skillLabel',label);
        Integer oldXP=old==null?0:M07Api.num(old.Daily_XP__c);
        Integer nextRev=revision(old)+1;
        Id pid=p.Id;
        Mark07_History__c row=old==null?new Mark07_History__c(Profile__c=pid,Record_Date__c=dt,External_Key__c=M07Api.key(p,'history-'+String.valueOf(dt))):old;
        row.Calculation_Version__c=M07V2Engine.VERSION;
        if(row.Time_Zone__c==null)row.Time_Zone__c=UserInfo.getTimeZone().getID();
        row.Revision__c=nextRev;
        row.AI_Summary__c=null; // A changed day invalidates the previous review.
        row.Last_Request_Id__c=req;row.Last_Request_Hash__c=hashValue;
        Set<String> earned=new Set<String>();
        for(M07Lifetime.Entry item:M07Lifetime.awards(pid))earned.add(item.vRuleKey);
        M07Studio.Settings prefs=M07Studio.getSettings(pid);
        Map<String,Integer> bonuses=new Map<String,Integer>();
        for(Object savedEvent:listJson(row.Achievements_JSON__c)){
            Map<String,Object> awardData=M07V2Inputs.objectMap(savedEvent);
            current.xp+=M07Api.num(awardData.get('bonus')==null?null:M07V2Inputs.numberValue(awardData.get('bonus')));
        }
        if(prefs.goals!=null && !prefs.goals.isEmpty() && current.logged){
            Set<Date> recorded=new Timeline(p,false).checkins;
            recorded.add(dt);
            Integer consecutive=M07Consistency.calculate(recorded,p.Journey_Start_Date__c,dt).currentStreak;
            Integer projected=M07Xp.reconcile(M07Api.num(p.Total_XP__c),oldXP,current.xp);
            for(M07Studio.Goal goal:prefs.goals){
                String key='GOAL_'+goal.code;
                Decimal actual=M07Studio.metric(goal,current.scores,projected,recorded.size(),consecutive);
                Boolean qualified=!current.finalized.containsKey(goal.metric)||current.finalized.get(goal.metric)==true;
                if(qualified && !earned.contains(key) && actual!=null && actual>=goal.target){
                    bonuses.put(key,goal.bonus);current.xp+=goal.bonus;
                }
            }
        }
        current.scores.put('xp',current.xp);
        row.Inputs_JSON__c=storedInputs;
        row.Scores_JSON__c=pack(current,32768);
        row.Tasks_JSON__c=pack(tasks,131072);
        if(row.Achievements_JSON__c==null)row.Achievements_JSON__c='[]';
        row.Daily_XP__c=current.xp;row.Saved_Amount__c=current.saved;row.Daily_Strain__c=current.dailyStrain;
        row.Finalized__c=current.logged;row.Work_Logged__c=current.worked;row.Work_Excluded__c=current.workExcluded;
        row.XP_JSON__c=pack(new Map<String,Object>{'daily'=>current.xp,'categoryXP'=>current.categoryXP,'skillXP'=>current.skillXP},32768);
        // Controlled server-only writes in API 64 (system DML). Reads and task deletion use user mode.
        // All record IDs originate from the authenticated, locked profile.
        if(old==null && dt==Date.today())row.Activity_JSON__c=M07Activity.current(p.Id);
        upsert row;
        M07Engine.Rules rules=M07Daily.context(p).rules;
        Integer xp=M07Xp.reconcile(M07Api.num(p.Total_XP__c),oldXP,current.xp);
        reconcileProgress(p,dt,prior,current,rules);
        Timeline timeline=new Timeline(p,false);
        Set<Date> logged=timeline.checkins;
        M07Consistency.Stats streak=M07Consistency.calculate(logged,p.Journey_Start_Date__c,Date.today());
        M07Rank.Standing standing=M07Rank.calculate(xp,rules);
        update new Mark07_Profile__c(Id=pid,Cumulative_Savings__c=timeline.totalSaved,Total_XP__c=xp,Rank__c=standing.rank,Level__c=standing.level,
            Current_Streak__c=streak.currentStreak,Longest_Streak__c=streak.longestStreak,Last_Recorded_Date__c=streak.mostRecent);
        p.Total_XP__c=xp;p.Rank__c=standing.rank;p.Level__c=standing.level;
        Set<String> awards=M07Achievements.unlock(logged,p.Journey_Start_Date__c,dt,rules,earned);
        awards.addAll(bonuses.keySet());
        List<Object> events=listJson(row.Achievements_JSON__c);
        List<M07Lifetime.Entry> newAwards=new List<M07Lifetime.Entry>();
        for(String award:awards){
            Map<String,Object> event=new Map<String,Object>{'key'=>award,'label'=>award,'earnedDate'=>dt,'unlockedAt'=>System.now()};
            if(bonuses.containsKey(award))event.put('bonus',bonuses.get(award));
            events.add(event);
            newAwards.add(M07Lifetime.fromFields(new Map<String,Object>{'Name'=>award.left(80),'Rule_Key__c'=>award,
                'External_Key__c'=>M07Api.key(p,'award-'+award),'Unlocked_At__c'=>System.now(),'Reward_XP__c'=>(bonuses.containsKey(award)?bonuses.get(award):0),'Evidence_JSON__c'=>pack(event,32768)}));
        }
        M07Lifetime.mergeAwards(pid,newAwards);
        row.Achievements_JSON__c=pack(events,32768);update row;
        // Date corrections affect later rolling metrics, cumulative savings and standing.
        // Refresh the month and all subsequent entries. The active working store is designed for a small archive window.
        refresh(p,timeline,Date.newInstance(dt.year(),dt.month(),1),rules);
    }
    private static void reconcileProgress(Mark07_Profile__c p,Date dt,M07V2Engine.Result prior,M07V2Engine.Result current,M07Engine.Rules rules){
        Id pid=p.Id;
        List<M07Lifetime.Entry> found=M07Lifetime.progress(pid);
        M07Api.require(found.size()<=500,'Progression capacity exceeded');
        Map<String,M07Lifetime.Entry> bySubject=new Map<String,M07Lifetime.Entry>();
        for(M07Lifetime.Entry item:found)bySubject.put(item.vScope+'|'+item.vSubjectKey,item);
        List<M07Lifetime.Entry> writes=new List<M07Lifetime.Entry>();
        for(String scope:new List<String>{'Category','Skill'}){
            Map<String,Integer> oldMap=prior==null?new Map<String,Integer>():scope=='Category'?prior.categoryXP:prior.skillXP;
            Map<String,Integer> newMap=scope=='Category'?current.categoryXP:current.skillXP;
            Set<String> subjects=new Set<String>();subjects.addAll(oldMap.keySet());subjects.addAll(newMap.keySet());
            for(String subject:subjects){
                M07Lifetime.Entry item=bySubject.get(scope+'|'+subject);
                if(item==null){
                    if(!newMap.containsKey(subject)||newMap.get(subject)==0)continue;
                    item=M07Lifetime.fromFields(new Map<String,Object>{'Name'=>subject.left(80),'Scope__c'=>scope,'Subject_Key__c'=>subject,
                        'External_Key__c'=>M07Api.key(p,'progress-'+scope+'-'+subject)});
                }
                Integer total=M07Mastery.replaceContribution(M07Api.num(item.vTotalXP),oldMap,newMap,subject);
                Set<String> evidence=new Set<String>();
                // Preserve previously earned evidence, never fabricate minutes or advanced evidence from ratings.
                if(item.vMastery!=null)for(M07Engine.Tier tier:rules.mastery){if(tier.name==item.vMastery){evidence.add(tier.name);break;}}
                M07Mastery.Progress standing=M07Mastery.calculate(total,M07Api.num(item.vPracticeMinutes),evidence,rules);
                item.vTotalXP=standing.xp;item.vLevel=standing.level;item.vMastery=standing.mastery;
                if(scope=='Skill'&&newMap.containsKey(subject)&&newMap.get(subject)>0&&(item.vLastPracticed==null||item.vLastPracticed<dt))item.vLastPracticed=dt;
                // On a removed last practice event, preserve only verified earlier legacy evidence. Later archive repair is separate.
                if(scope=='Skill'&&item.vLastPracticed==dt&&(!newMap.containsKey(subject)||newMap.get(subject)==0)){
                    item.vLastPracticed=null;
                    for(Mark07_History__c earlier:[SELECT Record_Date__c,XP_JSON__c FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c<:dt WITH USER_MODE ORDER BY Record_Date__c DESC LIMIT 180]){
                        Map<String,Object> evidenceXP=mapJson(earlier.XP_JSON__c);
                        if(evidenceXP.get('skillXP')!=null&&M07V2Inputs.objectMap(evidenceXP.get('skillXP')).containsKey(subject)){
                            item.vLastPracticed=earlier.Record_Date__c;break;
                        }
                    }
                }
                writes.add(item);
            }
        }
        M07Lifetime.mergeProgress(pid,writes);
    }
    public class Timeline {
        public Map<Date,Mark07_History__c> byDate=new Map<Date,Mark07_History__c>();
        public Set<Date> checkins=new Set<Date>();
        public Map<Date,Decimal> cumulative=new Map<Date,Decimal>(),monthTotals=new Map<Date,Decimal>(),monthBefore=new Map<Date,Decimal>();
        public Map<Date,Integer> xpThrough=new Map<Date,Integer>();
        public Decimal totalSaved=0;
        public Integer totalXP=0;
        public Date startDate;
        public M07ArchiveIndex writeIndex;
        public Timeline(Mark07_Profile__c p){initialize(p,true);}
        public Timeline(Mark07_Profile__c p,Boolean includeArchive){initialize(p,includeArchive);}
        private void initialize(Mark07_Profile__c p,Boolean includeArchive){
            startDate=p.V2_Start_Date__c;Id pid=p.Id;Date legacyEnd=startDate==null?Date.today().addDays(1):startDate;
            List<Mark07_History__c> rows=[SELECT Record_Date__c,Daily_XP__c,Saved_Amount__c,Daily_Strain__c,Finalized__c,Work_Logged__c,Work_Excluded__c
                FROM Mark07_History__c WHERE Profile__c=:pid WITH USER_MODE ORDER BY Record_Date__c LIMIT 10001];
            if(includeArchive)rows=M07Archive.mergeDays(rows,pid,startDate,Date.today().addDays(-30),10001,'index');
            else {writeIndex=M07ArchiveIndex.load(p);rows=writeIndex.mergeLive(rows);}
            M07Api.require(rows.size()<=10000,'History index capacity exceeded');
            for(Mark07_History__c row:rows){
                Date d=row.Record_Date__c,monthKey=Date.newInstance(d.year(),d.month(),1);
                M07Api.require(!byDate.containsKey(d),'Duplicate history date');
                byDate.put(d,row);
                if(!monthBefore.containsKey(monthKey))monthBefore.put(monthKey,totalSaved);
                Decimal savedAmount=row.Saved_Amount__c==null?0:row.Saved_Amount__c;
                totalSaved+=savedAmount;totalXP+=M07Api.num(row.Daily_XP__c);
                cumulative.put(d,totalSaved);xpThrough.put(d,totalXP);
                monthTotals.put(monthKey,(monthTotals.containsKey(monthKey)?monthTotals.get(monthKey):0)+savedAmount);
                if(row.Finalized__c)checkins.add(d);
            }
            List<Mark07_Daily__c> legacy=[SELECT Record_Date__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c<:legacyEnd AND V2_Revision__c=null AND Daily_XP__c!=null WITH USER_MODE LIMIT 10001];
            M07Api.require(legacy.size()<=10000,'Legacy history capacity exceeded');
            for(Mark07_Daily__c row:legacy)checkins.add(row.Record_Date__c);
        }
    }
    private static Boolean weekday(Date d){Integer offset=Math.mod(Date.newInstance(1900,1,1).daysBetween(d),7);return offset>=0&&offset<5;}
    private static Map<String,Object> project(Mark07_Profile__c p,Timeline t,Date dt,M07V2Engine.Result result,M07Engine.Rules rules){
        Date first=t.startDate==null?dt.addDays(1):dt.addDays(-29);
        if(t.startDate!=null&&first<t.startDate)first=t.startDate;
        Integer eligible=0,worked=0,strainDays=0,officeMissing=0,checkins=0,calendarDays=0;
        Decimal strain=0;
        for(Date dayValue=first;dayValue<=dt;dayValue=dayValue.addDays(1)){
            Mark07_History__c row=t.byDate.get(dayValue);
            if(row==null||!row.Work_Excluded__c){
                if(weekday(dayValue)||(row!=null&&row.Work_Logged__c)){eligible++;if(row!=null&&row.Work_Logged__c)worked++;}
            }
            if(dayValue>=dt.addDays(-13)){
                if(row!=null&&row.Daily_Strain__c!=null){strain+=row.Daily_Strain__c;strainDays++;}
                else if(weekday(dayValue)||(row!=null&&row.Work_Logged__c))officeMissing++;
            }
            calendarDays++;if(t.checkins.contains(dayValue))checkins++;
        }
        result.scores.put('consistency',eligible==0?null:100.0*worked/eligible);
        result.scores.put('checkinConsistency',calendarDays==0?null:100.0*checkins/calendarDays);
        result.scores.put('workStrain',strainDays<5?null:strain/strainDays);
        result.explanation.put('consistency',new Map<String,Object>{'worked'=>worked,'eligible'=>eligible,'from'=>first,'to'=>dt});
        result.explanation.put('workStrain',new Map<String,Object>{'observed'=>strainDays,'missingScheduledOrWorked'=>officeMissing,'status'=>strainDays<5?'insufficientData':'available'});
        Decimal actual=null,goal=p.Savings_Goal__c;
        if(t.startDate!=null&&dt>=t.startDate){actual=0;for(Date entryDate:t.cumulative.keySet())if(entryDate<=dt&&t.cumulative.get(entryDate)>actual)actual=t.cumulative.get(entryDate);}
        Decimal goalProgress=actual==null||goal==null||goal<=0?null:100*actual/goal;
        M07V2Engine.life(result,M07V2Engine.clip(goalProgress));
        Date monthKey=Date.newInstance(dt.year(),dt.month(),1),monthStart=monthKey;
        if(t.startDate!=null&&monthStart<t.startDate)monthStart=t.startDate;
        Date endDate=monthKey.addMonths(1).addDays(-1);
        if(endDate>Date.today())endDate=Date.today();
        Decimal monthSum=t.monthTotals.get(monthKey),beforeMonth=t.monthBefore.get(monthKey);
        if(t.startDate!=null&&dt>=t.startDate){if(monthSum==null)monthSum=0;if(beforeMonth==null){beforeMonth=0;for(Date entryDate:t.cumulative.keySet())if(entryDate<monthKey&&t.cumulative.get(entryDate)>beforeMonth)beforeMonth=t.cumulative.get(entryDate);}}
        Integer days=monthStart.daysBetween(endDate)+1,dayIndex=monthStart.daysBetween(dt)+1;
        Decimal allocated=monthSum==null||days<=0?null:(monthSum*dayIndex/days).setScale(2,RoundingMode.HALF_UP);
        Decimal priorAllocated=monthSum==null||days<=0?null:(monthSum*(dayIndex-1)/days).setScale(2,RoundingMode.HALF_UP);
        Decimal opening=p.Opening_Balance__c,actualBalance=opening==null||actual==null?null:opening+actual;
        Decimal smoothed=opening==null||beforeMonth==null||allocated==null?null:opening+beforeMonth+allocated;
        result.series.put('actualBalance',actualBalance);result.series.put('balance',smoothed);
        result.series.put('allocated',allocated);result.series.put('goalProgress',goalProgress);
        return new Map<String,Object>{'currency'=>'INR','openingBalance'=>opening,'goal'=>goal,'totalSaved'=>actual,
            'entry'=>result.saved,'actualBalance'=>actualBalance,'goalProgress'=>M07V2Engine.rounded(goalProgress),'allocated'=>allocated,
            'dailyAllocation'=>allocated==null?null:allocated-priorAllocated,'smoothedBalance'=>smoothed,'allocationFrom'=>monthStart,'allocationTo'=>endDate};
    }
    private static Map<String,Object> xpSnapshot(Mark07_Profile__c p,Timeline t,Date dt,M07V2Engine.Result result,M07Engine.Rules rules){
        Integer beforeV2=M07Api.num(p.Total_XP__c)-t.totalXP;
        M07Api.require(beforeV2>=0,'Lifetime XP reconciliation required');
        M07Rank.Standing rankValue=M07Rank.calculate(beforeV2+(t.xpThrough.containsKey(dt)?t.xpThrough.get(dt):0),rules);
        M07Consistency.Stats streak=M07Consistency.calculate(t.checkins,p.Journey_Start_Date__c,dt);
        return new Map<String,Object>{'daily'=>result.xp,'categoryXP'=>result.categoryXP,'skillXP'=>result.skillXP,'standing'=>rankValue,'streak'=>streak};
    }
    private static final Set<String> BADGE_KEYS=new Set<String>{'discipline','selfControl','willpower','intelligence','execution','comfortZone'};
    private static String badgeName(Decimal value,Id pid){
        List<Integer> cuts=M07Studio.getSettings(pid).badges;
        if(cuts!=null){
            List<String> names=new List<String>{'Bronze','Silver','Gold','Platinum','Diamond','Master','Eclipse'};
            for(Integer i=6;i>=0;i--)if(value>=cuts[i])return names[i];
        }
        return value>=98?'Eclipse':value>=95?'Master':value>=90?'Diamond':value>=75?'Platinum':value>=60?'Gold':value>=40?'Silver':'Bronze';}
    private static Map<String,Object> rollingBadges(Id pid,Date dt,Map<Date,M07V2Engine.Result> days){
        Map<String,Object> badges=new Map<String,Object>();
        for(String k:BADGE_KEYS){
            Integer countValue=0;Decimal sumValue=0;
            for(Integer offset=0;offset<30;offset++){
                M07V2Engine.Result entry=days.get(dt.addDays(-offset));
                if(entry==null||entry.scores.get(k)==null)continue;
                countValue++;sumValue+=entry.scores.get(k);
            }
            if(countValue>0){Decimal avg=sumValue/countValue;badges.put(k,new Map<String,Object>{'rank'=>badgeName(avg,pid),'mean'=>M07V2Engine.rounded(avg),'observations'=>countValue});}
        }
        return badges;
    }
    private static void refresh(Mark07_Profile__c p,Timeline t,Date fromDate,M07Engine.Rules rules){
        Id pid=p.Id;
        // Bound synchronous repair by the actual rows requiring JSON decoding. Fail atomically.
        Date lookback=fromDate.addDays(-29);
        List<Mark07_History__c> rows=[SELECT Id,Record_Date__c,Scores_JSON__c FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c>=:lookback WITH USER_MODE ORDER BY Record_Date__c LIMIT 210];
        M07Api.require(rows.size()<210,'Correction spans too many active history dates; batch repair required before saving');
        M07Api.require(t.writeIndex!=null,'Refresh requires a normal-DML timeline');
        Map<Date,M07V2Engine.Result> days=t.writeIndex.badgeDays(lookback);
        for(Mark07_History__c row:rows)days.put(row.Record_Date__c,resultOf(row));
        List<Mark07_History__c> writes=new List<Mark07_History__c>();
        for(Mark07_History__c row:rows){
            if(row.Record_Date__c<fromDate)continue;
            M07V2Engine.Result result=days.get(row.Record_Date__c);
            result.explanation.put('rollingBadges',rollingBadges(p.Id,row.Record_Date__c,days));
            row.Financial_JSON__c=pack(project(p,t,row.Record_Date__c,result,rules),32768);
            row.XP_JSON__c=pack(xpSnapshot(p,t,row.Record_Date__c,result,rules),32768);
            row.Scores_JSON__c=pack(result,32768);writes.add(row);
        }
        if(!writes.isEmpty())update writes;
    }
    private static Map<String,Decimal> healthMix(Map<String,Decimal> scores){
        Map<String,Decimal> mix=new Map<String,Decimal>();
        for(String k:new List<String>{'sleep','nutrition','activity','hygiene'}){
            Decimal v=scores.get(k);
            if(v!=null)mix.put(k,v*(k=='hygiene' ? 10 : 30));
        }
        return mix;
    }
    private static Map<String,Object> view(Mark07_Profile__c p,Mark07_History__c row,Timeline t,M07Engine.Rules rules){
        M07V2Engine.Result result=resultOf(row);
        Map<String,Object> finance=project(p,t,row.Record_Date__c,result,rules);
        M07V2Engine.finish(result);
        return new Map<String,Object>{'date'=>row.Record_Date__c,'aiSummary'=>row.AI_Summary__c,'externalKey'=>row.External_Key__c,'version'=>2,'source'=>'salesforce','calculationVersion'=>row.Calculation_Version__c,
            'timeZone'=>row.Time_Zone__c,'revision'=>row.Revision__c,'inputs'=>mapJson(row.Inputs_JSON__c),'scores'=>result.scores,'scoreUnits'=>result.scoreUnits,
            'healthMix'=>healthMix(result.scores),'series'=>result.series,'finalized'=>result.finalized,'explanation'=>result.explanation,'xp'=>xpSnapshot(p,t,row.Record_Date__c,result,rules),
            'activity'=>mapJson(row.Activity_JSON__c),'completedTasks'=>listJson(row.Tasks_JSON__c),'achievements'=>listJson(row.Achievements_JSON__c),'rollingBadges'=>result.explanation.get('rollingBadges'),'financial'=>finance};
    }
    public static Map<String,Object> readDay(Mark07_Profile__c p,Date dt){return readDay(p,dt,true);}
    private static Map<String,Object> readDay(Mark07_Profile__c p,Date dt,Boolean includeArchive){
        Mark07_History__c row=findDay(p,dt,includeArchive);
        if(row==null)return new Map<String,Object>{'date'=>dt,'revision'=>0,'exists'=>false,'inputs'=>new Map<String,Object>(),'scores'=>new Map<String,Object>(),
            'series'=>new Map<String,Object>(),'completedTasks'=>new List<Object>(),'achievements'=>new List<Object>()};
        Map<String,Object> out=view(p,row,new Timeline(p,includeArchive),M07Daily.context(p).rules);out.put('exists',true);return out;
    }
    public static Object page(Mark07_Profile__c p,Date fromDate,Date toDate,Date cursor,Integer pageSize,String metric){
        M07Api.require(fromDate<=toDate&&pageSize>=1&&pageSize<=10,'Invalid history range or page size');
        Date afterDate=cursor==null?fromDate.addDays(-1):cursor;
        List<Mark07_History__c> rows=Database.queryWithBinds('SELECT '+COLUMNS+' FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c>=:fromDate AND Record_Date__c<=:toDate AND Record_Date__c>:afterDate ORDER BY Record_Date__c LIMIT :queryLimit',
            new Map<String,Object>{'pid'=>p.Id,'fromDate'=>fromDate,'toDate'=>toDate,'afterDate'=>afterDate,'queryLimit'=>pageSize+1},AccessLevel.USER_MODE);
        M07Api.require(afterDate>=fromDate.addDays(-1)&&afterDate<=toDate,'Invalid cursor');
        rows=M07Archive.mergeDays(rows,p.Id,afterDate.addDays(1)>fromDate?afterDate.addDays(1):fromDate,toDate,pageSize+1,'full');
        Timeline timeline=new Timeline(p);M07Engine.Rules rules=M07Daily.context(p).rules;
        List<Object> items=new List<Object>();Date nextCursor;
        for(Mark07_History__c row:rows){
            if(items.size()==pageSize)break;
            Map<String,Object> snapshot=view(p,row,timeline,rules);
            if(metric==null)items.add(snapshot);
            else {
                Map<String,Object> scores=M07V2Inputs.objectMap(JSON.deserializeUntyped(JSON.serialize(snapshot.get('scores'))));
                Map<String,Object> series=M07V2Inputs.objectMap(snapshot.get('series'));
                M07Api.require(scores.containsKey(metric)||series.containsKey(metric),'Unknown metric');
                items.add(new Map<String,Object>{'date'=>row.Record_Date__c,'value'=>scores.containsKey(metric)?scores.get(metric):series.get(metric),'unit'=>M07V2Engine.unit(metric),'calculationVersion'=>row.Calculation_Version__c});
            }
            nextCursor=row.Record_Date__c;
        }
        return new Map<String,Object>{'items'=>items,'nextCursor'=>rows.size()>pageSize?nextCursor:null,'version'=>2,'ruleId'=>M07V2Engine.VERSION,
            'profile'=>settingsView(p),'rankRules'=>new Map<String,Object>{'ranks'=>rules.ranks,'mastery'=>rules.mastery,'xpPerLevel'=>rules.levelStep},'from'=>fromDate,'to'=>toDate};
    }
    public static Object finance(Mark07_Profile__c p,Date fromDate,Date toDate){
        M07Api.require(fromDate<=toDate&&fromDate.daysBetween(toDate)<=92,'Finance range must be <= 93 days');
        Timeline t=new Timeline(p);M07Engine.Rules rules=M07Daily.context(p).rules;List<Object> items=new List<Object>();
        if(t.startDate!=null)for(Date dt=fromDate<t.startDate?t.startDate:fromDate;dt<=toDate;dt=dt.addDays(1)){
            M07V2Engine.Result result=new M07V2Engine.Result();Mark07_History__c row=t.byDate.get(dt);
            if(row!=null)result.saved=row.Saved_Amount__c;
            Map<String,Object> item=project(p,t,dt,result,rules);item.put('date',dt);items.add(item);
        }
        return new Map<String,Object>{'items'=>items,'profile'=>settingsView(p)};
    }
    public static Map<String,Object> settingsView(Mark07_Profile__c p){
        return new Map<String,Object>{'profileKey'=>p.External_Key__c,'displayName'=>p.Display_Name__c,'trackingStart'=>p.Journey_Start_Date__c,
            'v2Start'=>p.V2_Start_Date__c,'openingBalance'=>p.Opening_Balance__c,'savingsGoal'=>p.Savings_Goal__c,'currency'=>'INR','timeZone'=>UserInfo.getTimeZone().getID()};
    }
    public static Object settings(Mark07_Profile__c p,Map<String,Object> input){
        Mark07_Profile__c change=new Mark07_Profile__c(Id=p.Id);
        for(String keyValue:input.keySet()){
            M07Api.require(keyValue=='openingBalance'||keyValue=='savingsGoal','Unsupported settings field');
            Decimal value=input.get(keyValue)==null?null:M07V2Inputs.numberValue(input.get(keyValue));
            M07Api.require(value==null||(Math.abs(value)<=99999999999999.99&&value.setScale(2)==value&&(keyValue!='savingsGoal'||value>0)),'Invalid monetary setting');
            if(keyValue=='openingBalance'){change.Opening_Balance__c=value;p.Opening_Balance__c=value;}else{change.Savings_Goal__c=value;p.Savings_Goal__c=value;}
        }
        Database.update(change,AccessLevel.USER_MODE);
        if(p.V2_Start_Date__c!=null)refresh(p,new Timeline(p,false),Date.today().addDays(-29),M07Daily.context(p).rules);
        return settingsView(p);
    }
    public static Object overview(Mark07_Profile__c p,Boolean rewards){
        return periodOverview(p,30);
    }
    public static Object periodOverview(Mark07_Profile__c p,Integer days){
        M07Api.require(days==7||days==30||days==90,'Choose 7, 30 or 90 days');
        Timeline t=new Timeline(p);M07Engine.Rules rules=M07Daily.context(p).rules;
        Id pid=p.Id;Date today=Date.today(),startDate=today.addDays(1-days);
        Map<String,Decimal> totals=new Map<String,Decimal>();Map<String,Integer> counts=new Map<String,Integer>();
        Map<String,Object> current;
        List<Mark07_History__c> periodRows=[SELECT Record_Date__c,Scores_JSON__c FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c>=:startDate AND Record_Date__c<=:today WITH USER_MODE ORDER BY Record_Date__c];
        for(Mark07_History__c row:M07Archive.mergeDays(periodRows,pid,startDate,today,days,'scores')){
            M07V2Engine.Result result=resultOf(row);project(p,t,row.Record_Date__c,result,rules);
            for(String k:result.scores.keySet()){
                Decimal v=result.scores.get(k);if(v==null)continue;
                totals.put(k,(totals.containsKey(k)?totals.get(k):0)+v);counts.put(k,(counts.containsKey(k)?counts.get(k):0)+1);
            }
            M07V2Engine.finish(result);current=new Map<String,Object>{'date'=>row.Record_Date__c,'scores'=>result.scores,'scoreUnits'=>result.scoreUnits};
        }
        Map<String,Decimal> averages=new Map<String,Decimal>();Map<String,String> badges=new Map<String,String>();
        for(String k:totals.keySet()){
            Decimal value=totals.get(k)/counts.get(k);averages.put(k,M07V2Engine.rounded(value));
            if(days==30 && (BADGE_KEYS.contains(k)||new Set<String>{'health','career','wellness','mental','happiness','economic'}.contains(k)))badges.put(k,badgeName(value,pid));
        }
        M07V2Engine.Result rolling=new M07V2Engine.Result();project(p,t,today,rolling,rules);M07V2Engine.finish(rolling);
        if(days!=30 && t.startDate!=null){
            Integer possible=0,worked=0,logged=0,totalDays=0;
            Date firstDay=startDate<t.startDate ? t.startDate : startDate;
            for(Date d=firstDay;d<=today;d=d.addDays(1)){
                Mark07_History__c h=t.byDate.get(d);
                if((h==null||!h.Work_Excluded__c)&&(weekday(d)||(h!=null&&h.Work_Logged__c))){
                    possible++;
                    if(h!=null&&h.Work_Logged__c)worked++;
                }
                totalDays++;
                if(t.checkins.contains(d))logged++;
            }
            rolling.scores.put('consistency',possible==0 ? null : M07V2Engine.rounded(100.0*worked/possible));
            rolling.scores.put('checkinConsistency',totalDays==0 ? null : M07V2Engine.rounded(100.0*logged/totalDays));
        }
        return new Map<String,Object>{'periodDays'=>days,'healthMix'=>healthMix(averages),'profile'=>settingsView(p),'progression'=>M07Rank.calculate(M07Api.num(p.Total_XP__c),rules),
            'streak'=>M07Consistency.calculate(t.checkins,p.Journey_Start_Date__c,today),'latest'=>current,'averages'=>averages,'sampleCounts'=>counts,'badges'=>badges,
            'rolling'=>new Map<String,Object>{'consistency'=>rolling.scores.get('consistency'),'checkinConsistency'=>rolling.scores.get('checkinConsistency'),'workStrain'=>rolling.scores.get('workStrain')},
            'mastery'=>M07Catalog.page(p,'progress',null,50),'achievements'=>M07Catalog.page(p,'rewards',null,50)};
    }
}