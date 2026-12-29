// Stateless Batch 02 boundary. All dates are local calendar dates supplied by the caller.
public with sharing class M07Engine {
    public class BadInputException extends Exception {}
    public static void check(Boolean ok, String reason) {
        if (ok != true) throw new BadInputException(reason);
    }
    public class Tier {
        public String name;
        public Integer minXP;
        public Boolean requiresEvidence;
    }
    public class Rules {
        public Integer version, taskPoints, practiceTarget, practiceBlock, practicePoints, practiceCap;
        public Integer trend, minimumDays, overload, lowEnergy, streakAward, returnGap, levelStep;
        public Map<String,Integer> life, health, career, mental, caps;
        public List<Tier> ranks, mastery;
    }
    public class Skill {
        public String category;
        public Integer targetMinutes;
        public Integer weeklyDays;
        public Integer priority;
        public List<Integer> weekdays;
        public Skill(String category, Integer targetMinutes) {
            this.category = category;
            this.targetMinutes = targetMinutes;
            priority = 1;
        }
    }
    public class Context {
        public Rules rules;
        public Map<String,Skill> skills = new Map<String,Skill>();
        public Set<String> disabled = new Set<String>();
        public String source = 'Packaged v2';
    }
    public class Day {
        public Date day;
        public String mode = 'Normal';
        public Map<String,Integer> actions = new Map<String,Integer>();
        public Map<String,Integer> ratings = new Map<String,Integer>();
        public Map<String,Integer> practice = new Map<String,Integer>();
        public Set<String> scheduled = new Set<String>();
        public Set<String> exempt = new Set<String>();
        public Set<String> plannedTasks = new Set<String>();
        public Set<String> completedTasks = new Set<String>();
        public Boolean recorded = false;
        public Boolean reflected = false;
        public String effort, expected, response;
    }
    public class Result {
        public Date day;
        public String mode;
        public Boolean recorded;
        public Map<String,Decimal> scores = new Map<String,Decimal>();
        public Map<String,Integer> categoryXP = new Map<String,Integer>();
        public Map<String,Integer> skillXP = new Map<String,Integer>();
        public Map<String,Integer> practice = new Map<String,Integer>();
        public Set<String> pending = new Set<String>();
        public Set<String> excluded = new Set<String>();
        public Integer xp = 0;
        public Integer energy, mpds, comparison, moneyStress;
        public Integer ruleVersion;
        public String source;
    }
    public static Rules defaults() {
        return (Rules)JSON.deserialize('{"version":2,"life":{"HEALTH":20,"MENTAL":15,"CAREER":15,"CREATIVITY":10,"PERSONALITY":10,"SPIRITUALITY":10,"ECONOMIC":5,"DISCIPLINE":10,"CONTROL":5},"health":{"sleep":25,"nutrition":20,"hydration":10,"activity":25,"care":5,"hair":5,"mobility":10},"career":{"office":35,"practice":30,"project":15,"learning":10,"satisfaction":10},"mental":{"anxiety":20,"overthinking":20,"comparison":15,"switching":15,"energy":10,"regulation":10,"control":10},"caps":{"HEALTH":20,"CAREER":25,"CREATIVITY":10,"PERSONALITY":10,"SPIRITUALITY":10,"TASKS":15,"REFLECTION":10},"taskPoints":5,"practiceTarget":30,"practiceBlock":15,"practicePoints":5,"practiceCap":20,"trend":10,"minimumDays":3,"overload":85,"lowEnergy":2,"streakAward":7,"returnGap":2,"ranks":[{"name":"Bronze I","minXP":0},{"name":"Silver","minXP":500},{"name":"Gold","minXP":1500},{"name":"Platinum","minXP":3000},{"name":"Diamond","minXP":6000},{"name":"Master","minXP":10000},{"name":"Eclipse","minXP":16000}],"mastery":[{"name":"Beginner","minXP":0,"requiresEvidence":false},{"name":"Intermediate","minXP":500,"requiresEvidence":true},{"name":"Advanced","minXP":1500,"requiresEvidence":true},{"name":"Mastered","minXP":3000,"requiresEvidence":true}],"levelStep":250}',Rules.class);
    }
    public static Context forUser() {
        Id actor = UserInfo.getUserId();
        List<Mark07_Profile__c> found = [SELECT Id, External_Key__c FROM Mark07_Profile__c
            WHERE User__c = :actor AND Active__c = true WITH USER_MODE LIMIT 2];
        check(found.size()==1,'Expected one active profile for this user.');
        Id profileId=found[0].Id;
        return load(found[0].External_Key__c,[SELECT External_Key__c, Type__c, Active__c,
            Skill_Status__c, Category__c, Settings_JSON__c FROM Mark07_Action__c
            WHERE Profile__c = :profileId AND Type__c NOT IN ('Task','Long Term Task','Goal','Problem','Learning Implementation') WITH USER_MODE]);
    }
    public static Context load(String profileKey,List<Mark07_Action__c> rows) {
        Context ctx = new Context();
        ctx.rules = defaults();
        String prefix = profileKey+'-';
        for (Mark07_Action__c row : rows) {
            if (row.External_Key__c == prefix+'engine-v2' && row.Active__c) {
                ctx.rules=(Rules)JSON.deserialize(row.Settings_JSON__c,Rules.class);
                ctx.source='Salesforce v2';
            }
        }
        for (Mark07_Action__c row : rows) {
            String key = row.External_Key__c;
            String shortKey = key.startsWith(prefix) ? key.substring(prefix.length()) : key;
            if (!row.Active__c) { ctx.disabled.add(shortKey); continue; }
            if (row.Type__c=='Rank Threshold' && shortKey=='ranks') {
                Map<String,Object> raw=(Map<String,Object>)JSON.deserializeUntyped(row.Settings_JSON__c);
                ctx.rules.ranks=(List<Tier>)JSON.deserialize(JSON.serialize(raw.get('tiers')),List<Tier>.class);
                ctx.rules.levelStep=Integer.valueOf(String.valueOf(raw.get('xpPerLevel')));
            }
            if (row.Type__c=='XP Rule' && shortKey=='mastery') {
                Map<String,Object> raw=(Map<String,Object>)JSON.deserializeUntyped(row.Settings_JSON__c);
                ctx.rules.mastery=(List<Tier>)JSON.deserialize(JSON.serialize(raw.get('tiers')),List<Tier>.class);
            }
            if (row.Type__c=='Skill' && row.Skill_Status__c=='Active') {
                Skill sk = String.isBlank(row.Settings_JSON__c) ? new Skill(row.Category__c,ctx.rules.practiceTarget)
                    : (Skill)JSON.deserialize(row.Settings_JSON__c,Skill.class);
                sk.category = row.Category__c;
                if (sk.targetMinutes==null) sk.targetMinutes=ctx.rules.practiceTarget;
                if (sk.priority==null) sk.priority=1;
                ctx.skills.put(key,sk);
            }
        }
        return ctx;
    }
    public static Result calculate(Day inputDay, Context ctx) {
        check(inputDay!=null && inputDay.day!=null,'A date is required.');
        Rules r=ctx.rules;
        check(r.version==2 && r.practiceBlock>0 && r.practicePoints>=0 && r.practiceCap>=0 &&
            r.taskPoints>=0 && r.levelStep>0 && r.minimumDays>=2 && r.minimumDays<=5 && r.trend>0,'Invalid rules.');
        Result resultData = new Result();
        resultData.day=inputDay.day;
        resultData.mode=inputDay.mode;
        resultData.recorded=inputDay.recorded;
        resultData.ruleVersion=r.version;
        resultData.source=ctx.source;
        M07Score scorer=new M07Score(inputDay,ctx,resultData);
        scorer.compute();
        M07Xp.award(inputDay,ctx,resultData);
        return resultData;
    }

    // Caller provides the trusted previous snapshot, current ledger totals and prior dates.
    // Replacing the same day is a delta against that date's previous contribution.
    public class Ledger {
        public Date startDay;
        public Integer totalXP=0;
        public Map<String,Integer> categoryTotals=new Map<String,Integer>();
        public Map<String,Integer> skillTotals=new Map<String,Integer>();
        public Map<String,Integer> minuteTotals=new Map<String,Integer>();
        public Map<String,Set<String>> evidence=new Map<String,Set<String>>();
        public Map<Date,Result> window=new Map<Date,Result>();
        public Set<Date> recordedDates=new Set<Date>();
        public Set<String> earned=new Set<String>();
        public Set<String> seen=new Set<String>();
    }
    public class Summary {
        public Result daily;
        public M07Rank.Standing standing;
        public Map<String,M07Mastery.Progress> skills=new Map<String,M07Mastery.Progress>();
        public Map<String,M07Mastery.Progress> categories=new Map<String,M07Mastery.Progress>();
        public M07Consistency.Stats consistency;
        public List<M07Insights.Notice> insights;
        public Set<String> awards;
    }
    private static Integer amount(Map<String,Integer> totals,String k){
        return totals.containsKey(k)?totals.get(k):0;
    }
    private static Set<String> badges(Ledger data,String k){
        return data.evidence.containsKey(k)?data.evidence.get(k):new Set<String>();
    }
    public static Summary preview(Day inputDay, Context ctx, Ledger data, Date asOf){
        check(data.startDay!=null && inputDay.day>=data.startDay && inputDay.day<=asOf,'Day outside tracking period.');
        Result previous=data.window.get(inputDay.day);
        check(previous!=null || !data.recordedDates.contains(inputDay.day),'Include previous snapshot for an edit.');
        if(previous==null)previous=new Result();
        Summary answer=new Summary();
        Result dailyResult=calculate(inputDay,ctx);
        answer.daily=dailyResult;
        Integer newTotal=M07Xp.reconcile(data.totalXP,previous.xp,dailyResult.xp);
        answer.standing=M07Rank.calculate(newTotal,ctx.rules);
        Set<String> subjects=new Set<String>();
        subjects.addAll(previous.skillXP.keySet());subjects.addAll(dailyResult.skillXP.keySet());
        subjects.addAll(data.skillTotals.keySet());subjects.addAll(ctx.skills.keySet());
        Map<String,String> competency=new Map<String,String>();
        for(String k:subjects){
            Integer xp=M07Mastery.replaceContribution(amount(data.skillTotals,k),previous.skillXP,dailyResult.skillXP,k);
            Integer mins=M07Mastery.replaceContribution(amount(data.minuteTotals,k),previous.practice,dailyResult.practice,k);
            M07Mastery.Progress prog=M07Mastery.calculate(xp,mins,badges(data,k),ctx.rules);
            answer.skills.put(k,prog);competency.put(k,prog.mastery);
        }
        Set<String> cats=new Set<String>();
        cats.addAll(data.categoryTotals.keySet());cats.addAll(previous.categoryXP.keySet());cats.addAll(dailyResult.categoryXP.keySet());
        for(String k:cats){
            Integer xp=M07Mastery.replaceContribution(amount(data.categoryTotals,k),previous.categoryXP,dailyResult.categoryXP,k);
            answer.categories.put(k,M07Mastery.calculate(xp,0,badges(data,k),ctx.rules));
        }
        Map<Date,Result> recent=data.window.clone();recent.put(inputDay.day,dailyResult);
        Set<Date> dates=data.recordedDates.clone();
        if(inputDay.recorded)dates.add(inputDay.day);
        else dates.remove(inputDay.day);
        answer.consistency=M07Consistency.calculate(dates,data.startDay,asOf);
        answer.awards=M07Achievements.unlock(dates,data.startDay,asOf,ctx.rules,data.earned);
        List<M07Insights.Notice> signals=M07Insights.evaluate(recent,asOf,ctx.rules,new Set<String>());
        answer.awards.addAll(M07Achievements.milestones(signals,competency,data.earned));
        answer.insights=new List<M07Insights.Notice>();
        for(M07Insights.Notice signal:signals)if(!data.seen.contains(signal.key))answer.insights.add(signal);
        return answer;
    }
}
