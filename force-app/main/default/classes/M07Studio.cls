public with sharing class M07Studio {
    public class Settings {
        public Boolean enabled,coach,privateMode;
        public Integer firstHour,lastHour,frequency,dailyCap,retention,levelStep,streakDays;
        public List<Integer> ranks,mastery,badges;
        public Map<String,String> channels;
        public List<Goal> goals;
    }
    public class Goal {
        public String code,metric;
        public Integer target,bonus;
    }
    private static Map<Id,Settings> cache=new Map<Id,Settings>();
    public static Settings getSettings(Id pid){
        if(!cache.containsKey(pid)){
            String raw=[SELECT Studio_Settings__c FROM Mark07_Profile__c WHERE Id=:pid].Studio_Settings__c;
            cache.put(pid,String.isBlank(raw)?new Settings():(Settings)JSON.deserialize(raw,Settings.class));
        }
        return cache.get(pid);
    }
    private static void steps(List<Integer> nums,Integer countValue,Integer ceiling){
        if(nums==null)return;
        M07Api.require(nums.size()==countValue && nums[0]==0,'Keep the first threshold at zero');
        Integer prior=-1;
        for(Integer n:nums){
            M07Api.require(n!=null && n>prior && n<=ceiling,'Thresholds must increase');
            prior=n;
        }
    }
    public static void applyTiers(M07Engine.Rules rules,Settings s){
        if(s.levelStep!=null)rules.levelStep=s.levelStep;
        if(s.streakDays!=null)rules.streakAward=s.streakDays;
        if(s.ranks!=null && s.ranks.size()==rules.ranks.size())
            for(Integer i=0;i<s.ranks.size();i++)rules.ranks[i].minXP=s.ranks[i];
        if(s.mastery!=null && s.mastery.size()==rules.mastery.size())
            for(Integer i=0;i<s.mastery.size();i++)rules.mastery[i].minXP=s.mastery[i];
    }
    @TestVisible private static void validate(Settings s,M07Engine.Rules rules){
        M07Api.require(s.enabled!=null && s.firstHour>=9 && s.lastHour<=21 && s.firstHour<=s.lastHour &&
            new Set<Integer>{3,6,12}.contains(s.frequency) && s.dailyCap>=1 && s.dailyCap<=10 &&
            s.retention>=1 && s.retention<=30 && s.channels!=null && s.channels.size()<=12,'Invalid reminder settings');
        for(String key:s.channels.keySet()){
            M07Api.require(new Set<String>{'plan','log','summary','reward','streak','task','checkin','rank','near'}.contains(key)
                && new Set<String>{'off','inbox','push','telegram','both'}.contains(s.channels.get(key)),'Invalid delivery choice');
        }
        M07Api.require(s.levelStep>=1 && s.levelStep<=100000 && s.streakDays>=2 && s.streakDays<=3650,'Invalid reward settings');
        steps(s.ranks,rules.ranks.size(),10000000);steps(s.mastery,rules.mastery.size(),10000000);steps(s.badges,7,100);
        Set<String> keys=new Set<String>();
        M07Api.require(s.goals!=null && s.goals.size()<=12,'Maximum twelve milestones');
        for(Goal g:s.goals){
            M07Api.require(g!=null && !String.isBlank(g.code) && Pattern.matches('[A-Z][A-Z0-9_]{1,29}',g.code) && keys.add(g.code)
                && new Set<String>{'health','career','wellness','mental','life','streak','xp','days'}.contains(g.metric)
                && g.target>=1 && g.target<=(g.metric=='xp'?10000000:(g.metric=='days'||g.metric=='streak'?10000:100))
                && g.bonus>=0 && g.bonus<=100,'Check milestone name, metric, threshold and XP');
        }
    }
    public static Decimal metric(Goal g,Map<String,Decimal> scores,Integer xp,Integer days,Integer streak){
        if(g.metric=='xp')return xp;
        if(g.metric=='days')return days;
        if(g.metric=='streak')return streak;
        return scores.get(g.metric);
    }
    public static Object handle(Mark07_Profile__c p,String method,String op){
        Id pid=p.Id;
        if(method=='GET'){
            Mark07_Profile__c row=[SELECT Delivery_Log__c,Total_XP__c,Current_Streak__c FROM Mark07_Profile__c WHERE Id=:pid];
            M07Engine.Rules rules=M07Daily.context(p).rules;
            Set<String> earned=new Set<String>();
            for(M07Lifetime.Entry e:M07Lifetime.awards(pid))earned.add(e.vRuleKey);
            Map<String,Decimal> recentScores=new Map<String,Decimal>();
            List<Mark07_History__c> recent=[SELECT Scores_JSON__c FROM Mark07_History__c WHERE Profile__c=:pid AND Finalized__c=true WITH USER_MODE ORDER BY Record_Date__c DESC LIMIT 1];
            if(!recent.isEmpty())recentScores=M07V2Store.resultOf(recent[0]).scores;
            return new Map<String,Object>{'recentScores'=>recentScores,'settings'=>getSettings(pid),'log'=>row.Delivery_Log__c,'ranks'=>rules.ranks,
                'mastery'=>rules.mastery,'step'=>rules.levelStep,'streak'=>rules.streakAward,'earned'=>earned,
                'xp'=>row.Total_XP__c,'currentStreak'=>row.Current_Streak__c,'profileKey'=>p.External_Key__c};
        }
        if(method=='PUT'){
            Settings prefs=(Settings)JSON.deserializeStrict(JSON.serialize(M07Api.body()),Settings.class);
            validate(prefs,M07Daily.context(p).rules);
            if(prefs.coach==true)M07Api.require(Test.isRunningTest()||FeatureManagement.checkPermission('M07_Use_Coach'),'Assign the Coach permission first');
            update new Mark07_Profile__c(Id=pid,Studio_Settings__c=JSON.serialize(prefs));
            cache.put(pid,prefs);
            return true;
        }
        if(op=='source'||op=='restore'||op=='plan')M07Api.require(FeatureManagement.checkPermission('M07_Restore_V2'),'Assign MARK 07 Restore V2 to restore data');
        if(op=='source'){
            Map<String,Object> payload=M07Api.body();
            String entity=(String)payload.get('entity');
            M07Api.require(new Set<String>{'config','phases','knowledge','tasks','actions'}.contains(entity),'Invalid source entity');
            if(entity=='config')for(Object raw:(List<Object>)payload.get('records')){
                String kind=(String)M07V2Inputs.objectMap(raw).get('Type__c');
                M07Api.require(!String.isBlank(kind) && !new Set<String>{'Task','Long Term Task','Goal','Problem','Learning Implementation','Plan','Notification'}.contains(kind),'Invalid config type');
            }
            Object result=M07Backup.restoreSources(p,'restore',payload);
            if(entity=='config')M07Daily.context(p);
            return result;
        }
        Map<String,Object> input=M07Api.body();
        if(op=='plan'){
            String k=(String)input.get('key');
            M07Api.require((String)input.get('profileKey')==p.External_Key__c && !String.isBlank(k) && k.length()<=100,'Invalid plan');
            if(!M07Catalog.rows(p,'plans',k,null,1).isEmpty() || M07Api.day((String)input.get('date'))<=Date.today())return 'skipped';
            Mark07_Action__c plan=new Mark07_Action__c(Profile__c=pid,External_Key__c=k,Type__c='Plan',Active__c=true);
            M07Catalog.apply(p,'plans',plan,new Map<String,Object>{'Name'=>input.get('name'),'Due_Date__c'=>input.get('date')},true);
            Database.insert(plan,AccessLevel.USER_MODE);return 'created';
        }
        if(op=='restore')return M07V2Store.restoreDay(p,input);
        M07Api.require(op=='email','Invalid operation');
        M07Coach.requireAccess();
        Date dt=M07Api.day((String)input.get('date'));
        String report=(String)M07V2Store.readDay(p,dt).get('aiSummary');
        M07Api.require(!String.isBlank(report),'No saved review');
        Messaging.SingleEmailMessage mail=new Messaging.SingleEmailMessage();
        mail.setTargetObjectId(UserInfo.getUserId());mail.setSaveAsActivity(false);mail.setUseSignature(false);
        mail.setSubject('MARK 07 | Daily review | '+String.valueOf(dt));mail.setPlainTextBody(report);
        Messaging.SendEmailResult[] results=Messaging.sendEmail(new Messaging.SingleEmailMessage[]{mail},false);
        M07Api.require(results[0].isSuccess(),'Salesforce rejected email. Check limits and sender.');
        return true;
    }
    public static void generate(Id pid,Date dt){
        M07Api.require(pid==M07Api.profile(false).Id,'Profile mismatch');
        List<Mark07_History__c> rows=[SELECT Id,Revision__c,AI_Summary__c,Scores_JSON__c,Achievements_JSON__c
            FROM Mark07_History__c WHERE Profile__c=:pid AND Record_Date__c=:dt WITH USER_MODE LIMIT 2];
        if(rows.size()!=1||String.isNotBlank(rows[0].AI_Summary__c))return;
        Mark07_History__c h=rows[0];
        M07V2Engine.Result day=M07V2Store.resultOf(h);
        Map<String,Object> facts=new Map<String,Object>();
        for(String k:new List<String>{'sleepHours','health.morningEnergy','health.sleepQuality','finance.impulse'}){
            Object val=day.series.get(k);
            if(val!=null && Pattern.matches('[0-9.]{1,6}',String.valueOf(val)))facts.put(k,val);
        }
        if(h.Achievements_JSON__c!=null)facts.put('unlocks',((List<Object>)JSON.deserializeUntyped(h.Achievements_JSON__c)).size());
        List<Mark07_Phase__c> phases=[SELECT Start_Date__c FROM Mark07_Phase__c WHERE Profile__c=:pid
            AND Status__c='Active' AND Start_Date__c<=:dt AND (End_Date__c=null OR End_Date__c>=:dt)
            WITH USER_MODE ORDER BY Start_Date__c DESC LIMIT 1];
        if(!phases.isEmpty())facts.put('phaseDay',phases[0].Start_Date__c.daysBetween(dt)+1);
        facts.put('openPrioritiesNow',[SELECT COUNT() FROM Mark07_Action__c WHERE Profile__c=:pid
            AND Priority__c='P1' AND Type__c IN ('Task','Long Term Task') AND Status__c='Open' WITH USER_MODE]);
        String report=M07Coach.dailyReview(dt,JSON.serialize(facts));
        if(facts.containsKey('sleepHours') && facts.containsKey('health.morningEnergy')){
            report+='\n\nSleep and energy\nYou logged '+String.valueOf(facts.get('sleepHours'))+' hours in bed and morning energy of '+
                String.valueOf(facts.get('health.morningEnergy'))+' out of 5.';
            if(M07V2Inputs.numberValue(facts.get('health.morningEnergy'))<=2)
                report+=' If you still feel drained, pick one priority and leave space for a break.';
        }
        if((Integer)facts.get('openPrioritiesNow')>0)report+='\n\nPriorities\nYou have '+String.valueOf(facts.get('openPrioritiesNow'))+' open P1 tasks. Start with the smallest useful step.';

        Mark07_History__c locked=[SELECT Id,Revision__c,AI_Summary__c FROM Mark07_History__c WHERE Id=:h.Id AND Profile__c=:pid FOR UPDATE];
        if(locked.Revision__c==h.Revision__c && String.isBlank(locked.AI_Summary__c)){
            locked.AI_Summary__c=report;update locked;
        }
    }
}
