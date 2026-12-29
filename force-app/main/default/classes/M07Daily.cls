public with sharing class M07Daily {
    public class Input {
        public String mode='Normal',effort,expected,response,feeling,thoughts,enjoyment,journal;
        public Decimal sleepHours;
        public Integer steps,workMinutes,thoughtMinutes;
        public Map<String,Integer> actions=new Map<String,Integer>(),ratings=new Map<String,Integer>(),practice=new Map<String,Integer>();
        public Set<String> scheduled=new Set<String>(),exempt=new Set<String>();
        public List<String> tags=new List<String>();
    }
    public class DoneTask {public String key,name,priority,obstacle;public Boolean completed=true;}
    public class Dismissed {public Set<String> seen=new Set<String>();}
    public static List<Mark07_Daily__c> findDays(Id pid,Date dt){
        return [SELECT Id,External_Key__c,Record_Date__c,Phase__c,Inputs_JSON__c,Scores_JSON__c,Tasks_JSON__c,Journal__c,Tags_JSON__c,Insights_JSON__c,Daily_XP__c,Consistency_Score__c
        FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c=:dt WITH USER_MODE LIMIT 2];
    }
    public static Mark07_Daily__c existing(Id pid,Date dt){
        List<Mark07_Daily__c> found=findDays(pid,dt);
        M07Api.require(found.size()<=1,'Duplicate daily date');return found.isEmpty()?null:found[0];
    }
    public static Input decode(Mark07_Daily__c row){
        Input i=row==null || String.isBlank(row.Inputs_JSON__c)?new Input():(Input)JSON.deserialize(row.Inputs_JSON__c,Input.class);
        if(row!=null){i.journal=row.Journal__c;if(!String.isBlank(row.Tags_JSON__c))i.tags=(List<String>)JSON.deserialize(row.Tags_JSON__c,List<String>.class);}
        return i;
    }
    public static List<DoneTask> completed(Mark07_Daily__c row){
        return row==null || String.isBlank(row.Tasks_JSON__c)?new List<DoneTask>():(List<DoneTask>)JSON.deserialize(row.Tasks_JSON__c,List<DoneTask>.class);
    }
    public static Dismissed dismissed(Mark07_Daily__c row){
        return row==null || String.isBlank(row.Insights_JSON__c)?new Dismissed():(Dismissed)JSON.deserialize(row.Insights_JSON__c,Dismissed.class);
    }
    public static Map<String,Object> read(Mark07_Profile__c p,Date dt){
        Mark07_Daily__c found=existing(p.Id,dt);
        return new Map<String,Object>{'date'=>dt,'exists'=>found!=null,'inputs'=>decode(found),'completedTasks'=>completed(found),
            'scores'=>found==null || String.isBlank(found.Scores_JSON__c)?null:JSON.deserializeUntyped(found.Scores_JSON__c),
            'configuration'=>M07Catalog.page(p,'config',null,50),'activeTasks'=>M07Catalog.page(p,'tasks',null,25)};
    }
    public static M07Engine.Context context(Mark07_Profile__c p){
        Id pid=p.Id;
        List<Mark07_Config__c> cfg=[SELECT External_Key__c,Type__c,Active__c,Skill_Status__c,Category__c,Settings_JSON__c FROM Mark07_Config__c WHERE Profile__c=:pid WITH USER_MODE LIMIT 501];
        M07Api.require(cfg.size()<=500,'Configuration capacity exceeded');
        return M07Engine.load(p.External_Key__c,cfg);
    }
    private static void range(Integer n,Integer maxValue){M07Api.require(n==null || (n>=0 && n<=maxValue),'Numeric input outside allowed range');}
    public static M07Engine.Day toDay(Input i,Date dt,M07Engine.Context ctx,List<DoneTask> tasks){
        M07Api.require(i.actions!=null && i.ratings!=null && i.practice!=null && i.scheduled!=null && i.exempt!=null && i.tags!=null,'Null collections not allowed');
        Set<String> allowedActions=new Set<String>{'sleep','office','project','walking','learning','routine-bath','routine-skincare','routine-haircare','routine-nutrition','routine-hydration','routine-gym','routine-cardio','routine-yoga','routine-pranayama','routine-surya-namaskar','routine-meditation','routine-spiritual-learning','routine-affirmations','routine-gratitude','routine-review-spending','routine-enjoyable-activity'};
        Set<String> allowedRatings=new Set<String>{'work','anxiety','overthinking','switching','comparison','mpds','energy','regulation','happiness','money-stress','low-mood'};
        for(String k:i.actions.keySet())M07Api.require(allowedActions.contains(k),'Unknown action '+k);
        for(String k:i.ratings.keySet())M07Api.require(allowedRatings.contains(k),'Unknown rating '+k);
        for(String k:i.scheduled)M07Api.require(ctx.skills.containsKey(k),'Unknown scheduled skill');
        for(String k:i.exempt)M07Api.require(allowedActions.contains(k) || ctx.skills.containsKey(k) || new Set<String>{'activity','mobility','practice','work'}.contains(k),'Unknown exemption key');
        M07Api.require(i.sleepHours==null || (i.sleepHours>=0 && i.sleepHours<=24),'Invalid sleep hours');
        range(i.steps,100000);range(i.workMinutes,1440);range(i.thoughtMinutes,1440);
        M07Api.require(i.effort==null || new Set<String>{'Yes','Partly','No','Not applicable'}.contains(i.effort),'Invalid effort');
        M07Api.require(i.expected==null || new Set<String>{'Yes','No','Uncertain','Not applicable'}.contains(i.expected),'Invalid expectation');
        M07Api.require(i.response==null || new Set<String>{'Accepted it','Affected but recovered','Still affected','Not applicable'}.contains(i.response),'Invalid response');
        M07Engine.Day d=new M07Engine.Day();d.day=dt;d.mode=i.mode;d.actions=i.actions;d.ratings=i.ratings;d.practice=i.practice;
        d.scheduled=i.scheduled;d.exempt=i.exempt;d.effort=i.effort;d.expected=i.expected;d.response=i.response;
        d.reflected=!String.isBlank(i.journal) || !String.isBlank(i.feeling);
        d.recorded=true;
        for(DoneTask t:tasks){d.plannedTasks.add(t.key);if(t.completed==true)d.completedTasks.add(t.key);}
        return d;
    }
    public static Object complete(Mark07_Profile__c p,String keyValue){
        Date dt=Date.today();Mark07_Daily__c old=existing(p.Id,dt);
        for(DoneTask done:completed(old))if(done.key==keyValue && done.completed==true)return read(p,dt);
        SObject taskRow=M07Catalog.find(p,'tasks',keyValue);
        DoneTask done=new DoneTask();done.key=keyValue;done.name=(String)taskRow.get('Name');done.priority=(String)taskRow.get('Priority__c');done.obstacle=(String)taskRow.get('Obstacle__c');
        Object answer=save(p,dt,new Map<String,Object>(),done);
        Database.delete(taskRow,AccessLevel.USER_MODE);
        return answer;
    }
    public static Object save(Mark07_Profile__c p,Date dt,Map<String,Object> patch,DoneTask extra){
        return persist(p,dt,patch,extra,null,null);
    }
    public static Object persist(Mark07_Profile__c p,Date dt,Map<String,Object> patch,DoneTask extra,List<DoneTask> restored,M07Engine.Context restoreContext){
        M07Api.require(p.V2_Start_Date__c==null,'Legacy saving is disabled after v2 activation');
        Id pid=p.Id;Date today=Date.today();
        M07Api.require(p.Journey_Start_Date__c!=null && dt>=p.Journey_Start_Date__c && dt<=today,'Day outside tracking period');
        Mark07_Daily__c row=existing(pid,dt);
        List<DoneTask> done=completed(row);
        if(extra!=null){for(Integer n=done.size()-1;n>=0;n--)if(done[n].key==extra.key)done.remove(n);done.add(extra);}
        if(dt==today && restored==null){
            Set<String> known=new Set<String>();for(DoneTask taskItem:done)known.add(taskItem.key);
            for(Mark07_Task__c taskRow:[SELECT External_Key__c,Name,Priority__c,Obstacle__c FROM Mark07_Task__c WHERE Profile__c=:pid AND (Due_Date__c=null OR Due_Date__c<=:dt) WITH USER_MODE LIMIT 101]){
                if(known.contains(taskRow.External_Key__c))continue;
                DoneTask item=new DoneTask();item.key=taskRow.External_Key__c;item.name=taskRow.Name;item.priority=taskRow.Priority__c;item.obstacle=taskRow.Obstacle__c;item.completed=false;done.add(item);
            }
        }
        M07Api.require(done.size()<=100,'Too many daily tasks');
        if(restored!=null){M07Api.require(row==null,'Restore cannot overwrite a day');done=restored;}
        Map<String,Object> merged=(Map<String,Object>)JSON.deserializeUntyped(JSON.serialize(decode(row)));
        for(String k:patch.keySet()){M07Api.require(merged.containsKey(k),'Unknown daily input '+k);merged.put(k,patch.get(k));}
        Input i=(Input)JSON.deserialize(JSON.serialize(merged),Input.class);
        M07Engine.Context ctx=context(p);
        M07Engine.Context historical=restoreContext==null?ctx:restoreContext;
        if(row!=null && !String.isBlank(row.Scores_JSON__c)){
            Map<String,Object> previous=(Map<String,Object>)JSON.deserializeUntyped(row.Scores_JSON__c);
            if(previous.containsKey('historicalContext'))historical=(M07Engine.Context)JSON.deserialize(JSON.serialize(previous.get('historicalContext')),M07Engine.Context.class);
        }
        // New active skills can be entered on today's record even if added after the first save.
        if(dt==today && restoreContext==null)for(String sk:ctx.skills.keySet())if(!historical.skills.containsKey(sk))historical.skills.put(sk,ctx.skills.get(sk));
        Set<String> validTags=new Set<String>();
        for(Mark07_Config__c tag:[SELECT External_Key__c FROM Mark07_Config__c WHERE Profile__c=:pid AND Type__c='Reflection Tag' WITH USER_MODE])validTags.add(tag.External_Key__c);
        M07Api.require(i.tags!=null,'Tags must be a list');
        for(String k:i.tags)M07Api.require(validTags.contains(k),'Unknown reflection tag');
        M07Engine.Day d=toDay(i,dt,historical,done);
        M07Engine.Ledger l=new M07Engine.Ledger();l.startDay=p.Journey_Start_Date__c;l.totalXP=M07Api.num(p.Total_XP__c);
        Map<String,Mark07_Progression__c> totals=new Map<String,Mark07_Progression__c>();
        for(Mark07_Progression__c t:[SELECT Id,External_Key__c,Scope__c,Subject_Key__c,Total_XP__c,Practice_Minutes__c,Mastery__c,Last_Practiced__c FROM Mark07_Progression__c WHERE Profile__c=:pid WITH USER_MODE LIMIT 501]){
            String subject=t.Subject_Key__c;String composite=t.Scope__c+'|'+subject;
            M07Api.require(!totals.containsKey(composite),'Duplicate progression');
            totals.put(composite,t);
            if(t.Scope__c=='Skill'){l.skillTotals.put(subject,M07Api.num(t.Total_XP__c));l.minuteTotals.put(subject,M07Api.num(t.Practice_Minutes__c));}
            else l.categoryTotals.put(subject,M07Api.num(t.Total_XP__c));
            if(!String.isBlank(t.Mastery__c)){
                Set<String> evidence=new Set<String>();
                for(M07Engine.Tier tier:historical.rules.mastery){evidence.add(tier.name);if(tier.name==t.Mastery__c)break;}
                if(t.Mastery__c!='Beginner' && historical.rules.mastery.size()>0){Boolean matched=false;for(M07Engine.Tier tier:historical.rules.mastery)if(tier.name==t.Mastery__c)matched=true;if(matched)l.evidence.put(subject,evidence);}
            }
        }
        M07Api.require(totals.size()<=500,'Progression capacity exceeded');
        for(Mark07_Daily__c dayRow:[SELECT Record_Date__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Daily_XP__c!=null WITH USER_MODE LIMIT 10001]){
            M07Api.require(!l.recordedDates.contains(dayRow.Record_Date__c),'Duplicate daily date');l.recordedDates.add(dayRow.Record_Date__c);
        }
        M07Api.require(l.recordedDates.size()<=10000,'History capacity exceeded');
        Date start=today.addDays(-4);
        for(Mark07_Daily__c dayRow:[SELECT Record_Date__c,Scores_JSON__c,Insights_JSON__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND ((Record_Date__c>=:start AND Record_Date__c<=:today) OR Record_Date__c=:dt) WITH USER_MODE LIMIT 7]){
            if(!String.isBlank(dayRow.Scores_JSON__c))l.window.put(dayRow.Record_Date__c,(M07Engine.Result)JSON.deserialize(dayRow.Scores_JSON__c,M07Engine.Result.class));
            l.seen.addAll(dismissed(dayRow).seen);
        }
        for(Mark07_Achievement__c a:[SELECT Rule_Key__c FROM Mark07_Achievement__c WHERE Profile__c=:pid WITH USER_MODE LIMIT 1001])l.earned.add(a.Rule_Key__c);
        M07Api.require(l.earned.size()<=1000,'Achievement capacity exceeded');
        M07Engine.Summary summary=M07Engine.preview(d,historical,l,today);
        summary.standing=M07Rank.calculate(summary.standing.xp,ctx.rules);
        M07Engine.Result r=summary.daily;
        if(row==null)row=new Mark07_Daily__c(Profile__c=pid,External_Key__c=M07Api.key(p,'day-'+String.valueOf(dt)),Record_Date__c=dt);
        row.Journal__c=i.journal;row.Tags_JSON__c=JSON.serialize(i.tags);i.journal=null;i.tags=new List<String>();
        row.Inputs_JSON__c=JSON.serialize(i);row.Tasks_JSON__c=JSON.serialize(done);
        Map<String,Object> snapshot=(Map<String,Object>)JSON.deserializeUntyped(JSON.serialize(r));snapshot.put('historicalContext',historical);
        row.Scores_JSON__c=JSON.serialize(snapshot);row.Daily_XP__c=r.xp;
        row.Life_Score__c=r.scores.get('LIFE');row.Health_Score__c=r.scores.get('HEALTH');row.Career_Score__c=r.scores.get('CAREER');
        row.Happiness_Score__c=r.scores.get('HAPPINESS');row.Mental_Score__c=r.scores.get('MENTAL');row.Creativity_Score__c=r.scores.get('CREATIVITY');row.Execution_Score__c=r.scores.get('EXECUTION');
        l.recordedDates.add(dt);
        row.Consistency_Score__c=M07Consistency.calculate(l.recordedDates,l.startDay,dt).percent;
        if(row.Phase__c==null){
            List<Mark07_Phase__c> phases=[SELECT Id,Parent_Phase__c FROM Mark07_Phase__c WHERE Profile__c=:pid AND Status__c!='Planned' AND Start_Date__c<=:dt AND (End_Date__c=null OR End_Date__c>=:dt) WITH USER_MODE ORDER BY Start_Date__c DESC LIMIT 20];
            if(!phases.isEmpty()){row.Phase__c=phases[0].Id;for(Mark07_Phase__c ph:phases)if(ph.Parent_Phase__c!=null){row.Phase__c=ph.Id;break;}}
        }
        // Server-controlled fields are never accepted from the caller. All writes scoped to the locked profile.
        M07Api.require(Schema.SObjectType.Mark07_Daily__c.isAccessible(),'Daily access not permitted');
        upsert row;
        List<Mark07_Daily__c> later=new List<Mark07_Daily__c>();
        Date endWindow=dt.addDays(6);
        for(Mark07_Daily__c nextDay:[SELECT Id,Record_Date__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c>:dt AND Record_Date__c<=:endWindow WITH USER_MODE]){
            later.add(new Mark07_Daily__c(Id=nextDay.Id,Consistency_Score__c=M07Consistency.calculate(l.recordedDates,l.startDay,nextDay.Record_Date__c).percent));
        }
        if(!later.isEmpty())update later;
        p.Total_XP__c=summary.standing.xp;p.Rank__c=summary.standing.rank;p.Level__c=summary.standing.level;
        p.Current_Streak__c=summary.consistency.currentStreak;p.Longest_Streak__c=summary.consistency.longestStreak;p.Last_Recorded_Date__c=summary.consistency.mostRecent;
        update new Mark07_Profile__c(Id=p.Id,Total_XP__c=p.Total_XP__c,Rank__c=p.Rank__c,Level__c=p.Level__c,Current_Streak__c=p.Current_Streak__c,Longest_Streak__c=p.Longest_Streak__c,Last_Recorded_Date__c=p.Last_Recorded_Date__c);
        List<Mark07_Progression__c> changes=new List<Mark07_Progression__c>();
        for(String scope:new List<String>{'Category','Skill'}){
            Map<String,M07Mastery.Progress> mapRows=scope=='Category'?summary.categories:summary.skills;
            for(String subject:mapRows.keySet()){
                M07Mastery.Progress value=mapRows.get(subject);
                Mark07_Progression__c prog=totals.get(scope+'|'+subject);
                if(prog==null)prog=new Mark07_Progression__c(Name=subject.left(80),Profile__c=pid,External_Key__c=M07Api.key(p,'progress-'+scope+'-'+subject),Scope__c=scope,Subject_Key__c=subject);
                prog.Total_XP__c=value.xp;prog.Practice_Minutes__c=value.minutes;prog.Level__c=value.level;prog.Mastery__c=value.mastery;
                if(scope=='Skill' && r.practice.get(subject)>0 && (prog.Last_Practiced__c==null || dt>prog.Last_Practiced__c))prog.Last_Practiced__c=dt;
                changes.add(prog);
            }
        }
        Set<String> repair=new Set<String>();
        for(Mark07_Progression__c prog:changes)if(prog.Scope__c=='Skill' && prog.Last_Practiced__c==dt && (r.practice.get(prog.Subject_Key__c)==null || r.practice.get(prog.Subject_Key__c)==0))repair.add(prog.Subject_Key__c);
        if(!repair.isEmpty()){
            Map<String,Date> latest=new Map<String,Date>();
            List<Mark07_Daily__c> history=[SELECT Record_Date__c,Scores_JSON__c FROM Mark07_Daily__c WHERE Profile__c=:pid AND Record_Date__c<:dt AND Daily_XP__c!=null WITH USER_MODE ORDER BY Record_Date__c DESC LIMIT 61];
            for(Mark07_Daily__c past:history){
                if(String.isBlank(past.Scores_JSON__c))continue;
                M07Engine.Result snapshotDay=(M07Engine.Result)JSON.deserialize(past.Scores_JSON__c,M07Engine.Result.class);
                for(String sk:repair)if(!latest.containsKey(sk) && snapshotDay.practice.get(sk)>0)latest.put(sk,past.Record_Date__c);
                if(latest.size()==repair.size())break;
            }
            M07Api.require(history.size()<=60 || latest.size()==repair.size(),'Older practice history repair needs an administrator');
            for(Mark07_Progression__c prog:changes)if(prog.Scope__c=='Skill' && repair.contains(prog.Subject_Key__c))prog.Last_Practiced__c=latest.get(prog.Subject_Key__c);
        }
        if(!changes.isEmpty())upsert changes;
        List<Mark07_Achievement__c> awards=new List<Mark07_Achievement__c>();
        for(String award:summary.awards)awards.add(new Mark07_Achievement__c(Name=award.left(80),Profile__c=pid,External_Key__c=M07Api.key(p,'award-'+award),Rule_Key__c=award,Unlocked_At__c=System.now(),Reward_XP__c=0));
        if(!awards.isEmpty())insert awards;
        syncNotices(p,summary,today);
        return new Map<String,Object>{'date'=>dt,'daily'=>r,'progression'=>summary.standing,'consistency'=>summary.consistency,'awards'=>summary.awards,'completedTasks'=>done};
    }
    private static void syncNotices(Mark07_Profile__c p,M07Engine.Summary summary,Date dt){
        Id pid=p.Id;Boolean existingDayMissing=existing(pid,dt)==null;Map<String,Mark07_Notification__c> prior=new Map<String,Mark07_Notification__c>();
        for(Mark07_Notification__c n:[SELECT Id,External_Key__c,Type__c FROM Mark07_Notification__c WHERE Profile__c=:pid AND Window_End__c=:dt WITH USER_MODE LIMIT 101])prior.put(n.External_Key__c,n);
        List<Mark07_Notification__c> writes=new List<Mark07_Notification__c>();
        for(M07Insights.Notice n:summary.insights){
            if(existingDayMissing)break;
            String keyValue=M07Api.key(p,'notice-'+n.key);
            Mark07_Notification__c saved=prior.remove(keyValue);
            if(saved==null)saved=new Mark07_Notification__c(Profile__c=pid,External_Key__c=keyValue,Occurred_At__c=System.now(),Window_End__c=dt);
            saved.Title__c=n.subject+' · '+n.kind;saved.Subject_Key__c=n.subject;saved.Type__c=n.kind;saved.Message__c=n.message;writes.add(saved);
        }
        for(String award:summary.awards)writes.add(new Mark07_Notification__c(Profile__c=pid,External_Key__c=M07Api.key(p,'award-notice-'+award),Title__c='Achievement unlocked',Type__c='Achievement',Subject_Key__c=award,Message__c=award,Occurred_At__c=System.now(),Window_End__c=dt));
        List<Mark07_Notification__c> stale=new List<Mark07_Notification__c>();
        for(Mark07_Notification__c n:prior.values())if(n.Type__c!='Achievement')stale.add(n);
        if(!stale.isEmpty())delete stale;
        if(!writes.isEmpty())upsert writes;
    }
    public static Object dismiss(Mark07_Profile__c p,String k){
        SObject item=M07Catalog.find(p,'notifications',k);
        Date dt=(Date)item.get('Window_End__c');
        Mark07_Daily__c row=dt==null?null:existing(p.Id,dt);
        if(row!=null && (String)item.get('Type__c')!='Achievement'){
            Dismissed state=dismissed(row);
            state.seen.add(String.valueOf(dt)+'-'+item.get('Subject_Key__c')+'-'+item.get('Type__c'));
            row.Insights_JSON__c=JSON.serialize(state);update row;
        }
        delete item;
        return new Map<String,Object>{'deleted'=>k};
    }
}
