@IsTest
private class M07EngineTest {
    private static Date today(){return Date.newInstance(2026,12,26);}
    private static M07Engine.Context setupRules(){
        M07Engine.Context c=M07Engine.load('test',new List<Mark07_Action__c>());
        c.skills.put('dsa',new M07Engine.Skill('CAREER',30));
        c.skills.put('english',new M07Engine.Skill('PERSONALITY',20));
        return c;
    }
    private static M07Engine.Day full(){
        M07Engine.Day d=new M07Engine.Day();
        d.day=today();d.recorded=true;d.reflected=true;
        for(String key:new List<String>{'sleep','routine-nutrition','routine-hydration','routine-gym','routine-bath','routine-skincare','routine-haircare','routine-yoga','office','project','learning','routine-enjoyable-activity','routine-meditation','routine-spiritual-learning','routine-affirmations','routine-gratitude','routine-review-spending'})d.actions.put(key,100);
        for(String key:new List<String>{'mpds','anxiety','overthinking','comparison'})d.ratings.put(key,1);
        for(String key:new List<String>{'energy','switching','regulation','work','happiness'})d.ratings.put(key,5);
        d.effort='Yes';d.expected='Yes';
        d.scheduled.add('english');d.practice.put('english',20);
        d.plannedTasks.addAll(new Set<String>{'a','b','c'});d.completedTasks.addAll(d.plannedTasks);
        return d;
    }
    @IsTest static void substitutionsAndRest(){
        M07Engine.Context c=setupRules();
        M07Engine.Day d=full();
        M07Engine.Result first=M07Engine.calculate(d,c);
        System.assertEquals(100,first.xp);
        System.assertEquals(100.0,first.scores.get('LIFE'));
        d.actions.put('routine-cardio',100);
        System.assertEquals(first.xp,M07Engine.calculate(d,c).xp);
        d.actions.remove('routine-gym');
        System.assertEquals(100.0,M07Engine.calculate(d,c).scores.get('HEALTH'));
        d.actions.remove('routine-cardio');d.actions.put('walking',50);
        System.assertEquals(87.50,M07Engine.calculate(d,c).scores.get('HEALTH'));
        d.actions.put('walking',0);
        System.assertEquals(75.0,M07Engine.calculate(d,c).scores.get('HEALTH'));
        d.mode='Recovery';d.actions.remove('walking');d.practice.clear();
        M07Engine.Result rest=M07Engine.calculate(d,c);
        System.assertEquals(100.0,rest.scores.get('HEALTH'));
        System.assert(rest.excluded.contains('activity'));
        System.assertEquals(0,rest.categoryXP.get('CAREER'));
        d.mode='Weekend';d.actions.remove('office');d.actions.put('walking',100);
        System.assertEquals(100.0,M07Engine.calculate(d,c).scores.get('CAREER'));
        d.mode='Emergency';
        System.assert(M07Engine.calculate(d,c).excluded.contains('activity'));
        d.mode='Travel';
        System.assert(M07Engine.calculate(d,c).excluded.contains('mobility'));
        d.mode='Custom';d.exempt.add('office');
        System.assertEquals(100.0,M07Engine.calculate(d,c).scores.get('HEALTH'));
    }
    @IsTest static void independentRatings(){
        M07Engine.Day d=full();M07Engine.Context c=setupRules();
        d.ratings.put('happiness',1);
        System.assertEquals(100.0,M07Engine.calculate(d,c).scores.get('LIFE'));
        d.ratings.put('mpds',5);
        M07Engine.Result res=M07Engine.calculate(d,c);
        System.assertEquals(0.0,res.scores.get('MPDS'));
        System.assertEquals(100.0,res.scores.get('MENTAL'));
        System.assertEquals(95.0,res.scores.get('LIFE'));
        System.assertEquals(100,res.xp);
        d.ratings.put('mpds',1);d.expected='No';d.response='Still affected';
        res=M07Engine.calculate(d,c);
        System.assertEquals(98.50,res.scores.get('LIFE'));
        System.assertEquals(97.0,res.scores.get('MENTAL'));
        d.response='Affected but recovered';
        System.assertEquals(85.0,M07Engine.calculate(d,c).scores.get('CONTROL'));
        d.response='Accepted it';
        System.assertEquals(100.0,M07Engine.calculate(d,c).scores.get('CONTROL'));
        d.effort='Partly';
        System.assertEquals(50.0,M07Engine.calculate(d,c).scores.get('CONTROL'));
        d.effort='No';
        System.assertEquals(25.0,M07Engine.calculate(d,c).scores.get('CONTROL'));
        d.effort='Not applicable';
        System.assertEquals(null,M07Engine.calculate(d,c).scores.get('CONTROL'));
    }
    @IsTest static void missingAndInvalid(){
        M07Engine.Context c=setupRules();M07Engine.Day d=new M07Engine.Day();d.day=today();
        M07Engine.Result res=M07Engine.calculate(d,c);
        System.assertEquals(null,res.scores.get('LIFE'));
        System.assertEquals(null,res.scores.get('EXECUTION'));
        System.assertEquals(0,res.xp);
        d.actions.put('routine-gym',100);
        System.assertEquals(null,M07Engine.calculate(d,c).scores.get('HEALTH'));
        d.ratings.put('anxiety',6);
        try{ M07Engine.calculate(d,c);System.assert(false); }catch(M07Engine.BadInputException e){ System.assert(e.getMessage().contains('Ratings')); }
        d.ratings.clear();d.practice.put('future',10);
        try{ M07Engine.calculate(d,c);System.assert(false); }catch(M07Engine.BadInputException e){ System.assert(e.getMessage().contains('skill')); }
    }
    @IsTest static void skillAndRank(){
        M07Engine.Context c=setupRules();M07Engine.Day d=full();
        d.practice.put('dsa',120);
        M07Engine.Result res=M07Engine.calculate(d,c);
        System.assertEquals(20,res.skillXP.get('dsa'));
        System.assertEquals(100,res.xp);
        System.assertEquals(740,M07Xp.reconcile(750,70,60));
        System.assertEquals(740,M07Xp.reconcile(740,60,60));
        System.assertEquals(80,M07Mastery.replaceContribution(100,res.skillXP,new Map<String,Integer>(),'dsa'));
        System.assertEquals('Beginner',M07Mastery.calculate(3000,400,new Set<String>(),c.rules).mastery);
        System.assertEquals('Mastered',M07Mastery.calculate(3000,400,new Set<String>{'Mastered'},c.rules).mastery);
        c.skills.get('dsa').weeklyDays=3;
        System.assertEquals(2,M07Mastery.weeklyRemaining(c.skills.get('dsa'),new Set<Date>{today(),today().addDays(-7)},today()));
        System.assertEquals('Bronze I',M07Rank.calculate(499,c.rules).rank);
        System.assertEquals('Silver',M07Rank.calculate(500,c.rules).rank);
        System.assertEquals(3,M07Rank.calculate(500,c.rules).level);
        System.assertEquals(0,M07Rank.calculate(16000,c.rules).remaining);
        d.scheduled.add('dsa');d.practice.remove('dsa');
        System.assert(M07Engine.calculate(d,c).pending.contains('dsa'));
    }
    @IsTest static void history(){
        M07Engine.Rules r=setupRules().rules;
        Date dt=today();Set<Date> dates=new Set<Date>();
        Map<Date,M07Engine.Result> history=new Map<Date,M07Engine.Result>();
        System.assertEquals('Insufficient Data',M07Insights.evaluate(history,dt,r,new Set<String>())[0].kind);
        for(Integer i=0;i<7;i++){
            Date key=dt.addDays(i-6);dates.add(key);
            M07Engine.Result row=new M07Engine.Result();
            row.day=key;row.recorded=true;row.energy=2;row.comparison=i<4?1:4;row.moneyStress=row.comparison;
            row.scores=new Map<String,Decimal>{'MPDS'=>i*15,'CAREER'=>i*15,'HAPPINESS'=>100-i*15,'EXECUTION'=>90};
            history.put(key,row);
        }
        M07Consistency.Stats st=M07Consistency.calculate(dates,dt.addDays(-20),dt);
        System.assertEquals(7,st.currentStreak);System.assertEquals(100.0,st.percent);
        Set<String> awards=M07Achievements.unlock(dates,dt.addDays(-20),dt,r,new Set<String>{'FIRST_CHECKIN'});
        System.assertEquals(new Set<String>{'STREAK_7'},awards);
        List<M07Insights.Notice> signals=M07Insights.evaluate(history,dt,r,new Set<String>());
        Set<String> seen=new Set<String>(),kinds=new Set<String>();
        for(M07Insights.Notice n:signals){seen.add(n.key);kinds.add(n.kind);}
        System.assert(kinds.contains('Overclock') && kinds.contains('Suggestion') && kinds.contains('Decline'));
        System.assertEquals(0,M07Insights.evaluate(history,dt,r,seen).size());
        System.assert(M07Achievements.milestones(signals,new Map<String,String>(),new Set<String>()).contains('SELF_DISCIPLINE'));
        dates.remove(dt.addDays(-1));dates.remove(dt.addDays(-2));
        System.assert(M07Achievements.unlock(dates,dt.addDays(-20),dt,r,new Set<String>()).contains('RETURN'));
    }
    @IsTest static void readSettings(){
        M07Engine.Rules r=M07Engine.defaults();
        r.taskPoints=4;
        List<Mark07_Action__c> rows=new List<Mark07_Action__c>{
            new Mark07_Action__c(Active__c=true,External_Key__c='p-engine-v2',Settings_JSON__c=JSON.serialize(r)),
            new Mark07_Action__c(Active__c=true,External_Key__c='p-ranks',Type__c='Rank Threshold',Settings_JSON__c=JSON.serialize(new Map<String,Object>{'tiers'=>r.ranks,'xpPerLevel'=>250})),
            new Mark07_Action__c(Active__c=true,External_Key__c='p-mastery',Type__c='XP Rule',Settings_JSON__c=JSON.serialize(new Map<String,Object>{'tiers'=>r.mastery})),
            new Mark07_Action__c(Active__c=true,External_Key__c='p-skill-js',Category__c='CAREER',Type__c='Skill',Skill_Status__c='Active',Settings_JSON__c='{"unit":"minutes","weekdays":[6]}'),
            new Mark07_Action__c(Active__c=true,External_Key__c='p-skill-art',Type__c='Skill',Skill_Status__c='Future'),
            new Mark07_Action__c(Active__c=false,External_Key__c='p-routine-bath')};
        M07Engine.Context c=M07Engine.load('p',rows);
        System.assertEquals(4,c.rules.taskPoints);System.assertEquals(1,c.skills.size());
        M07Engine.Day d=full();d.scheduled.clear();d.practice.clear();
        System.assert(M07Engine.calculate(d,c).pending.contains('p-skill-js'));
        System.assert(c.disabled.contains('routine-bath'));
    }

    @IsTest static void replay(){
        M07Engine.Context c=setupRules();
        M07Engine.Day d=full();
        M07Engine.Ledger ledger=new M07Engine.Ledger();
        ledger.startDay=today().addDays(-10);
        M07Engine.Summary first=M07Engine.preview(d,c,ledger,today());
        System.assertEquals(100,first.standing.xp);
        ledger.window.put(today(),first.daily);ledger.totalXP=first.standing.xp;
        ledger.recordedDates.add(today());ledger.earned.addAll(first.awards);
        ledger.categoryTotals=first.daily.categoryXP.clone();
        ledger.skillTotals=first.daily.skillXP.clone();ledger.minuteTotals=first.daily.practice.clone();
        M07Engine.Summary repeated=M07Engine.preview(d,c,ledger,today());
        System.assertEquals(100,repeated.standing.xp);
        System.assertEquals(20,repeated.skills.get('english').minutes);
        System.assertEquals(0,repeated.awards.size());
        d.actions.put('routine-gym',0);
        System.assertEquals(95,M07Engine.preview(d,c,ledger,today()).standing.xp);
        System.assertEquals(100,ledger.totalXP);
    }
}
